package com.clothpath.typeball.typeball

import android.content.res.AssetManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.SurfaceTexture
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLSurface
import android.opengl.GLES30.*
import android.opengl.Matrix
import android.os.Handler
import android.os.HandlerThread
import android.util.Log
import com.clothpath.typeball.core.SelectricLayout.Keybed
import com.clothpath.typeball.core.TypeWheel
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicBoolean

/** One immutable pose, handed from the main thread to the GL thread. */
internal data class TypeballFrame(
    val wheel: TypeWheel,
    val spin: Float,
    val pitch: Float,
    val offsetY: Float,
    val offsetZ: Float,
    val ink: Float,
    val slot: Int,
    val loupeY: Float? = 0f,
)

/**
 * Draws one element on the shared GL thread, only when its pose or surface changes.
 * The EGL context and the uploaded meshes and maps live for the whole process, so
 * showing the keyboard again only creates a window surface.
 */
internal class TypeballRenderer(
    private val assets: AssetManager,
    private val art: String,
    private val onFailure: () -> Unit,
) {
    @Volatile private var frame: TypeballFrame? = null
    private val queued = AtomicBoolean()

    // GL thread only.
    private var texture: SurfaceTexture? = null
    private var window: EGLSurface = EGL14.EGL_NO_SURFACE
    private var target: Gpu.Target? = null
    private var width = 0
    private var height = 0

    // Instrumentation: frames presented, GL errors seen and the last draw including glFinish.
    @Volatile var frames = 0
        private set
    @Volatile var errors = 0
        private set
    @Volatile var lastDrawNanos = 0L
        private set
    @Volatile var measure = false

    fun show(next: TypeballFrame) {
        if (next == frame) return
        frame = next
        request()
    }

    /** 预先把字球网格与遮挡图在 GL 线程载入并缓存；换球时主线程不读盘。 */
    fun preload(wheels: List<TypeWheel>) {
        Gpu.handler.post { Gpu.preload(assets, art, wheels) }
    }

    private fun request() {
        if (queued.compareAndSet(false, true)) Gpu.handler.post(::draw)
    }

    fun attach(surface: SurfaceTexture, w: Int, h: Int) {
        Gpu.handler.post {
            texture = surface
            width = w
            height = h
        }
        Gpu.handler.post(::draw)
    }

    fun resize(w: Int, h: Int) {
        Gpu.handler.post {
            width = w
            height = h
            draw()
        }
    }

    fun detach(surface: SurfaceTexture) {
        Gpu.handler.post {
            if (texture === surface) {
                Gpu.release(window, target)
                window = EGL14.EGL_NO_SURFACE
                target = null
                texture = null
            }
            surface.release()
        }
    }

    /** Test hook: what a lost context looks like to the next draw. */
    internal fun loseContextForTest() {
        Gpu.handler.post {
            Gpu.destroyContextForTest()
            draw()
        }
    }

    private fun draw() {
        queued.set(false)
        val surface = texture ?: return
        val pose = frame ?: return
        if (width <= 0 || height <= 0) return
        try {
            // A lost context surfaces as a failed makeCurrent or swap: rebuild once.
            if (!present(surface, pose)) {
                Log.w(TAG, "EGL context lost, rebuilding")
                Gpu.release(window, null)
                window = EGL14.EGL_NO_SURFACE
                target = null
                Gpu.reset()
                check(present(surface, pose)) { "EGL ${EGL14.eglGetError()}" }
            }
        } catch (error: Exception) {
            Log.e(TAG, "Typeball unavailable", error)
            errors++
            onFailure()
        }
    }

    private fun present(surface: SurfaceTexture, pose: TypeballFrame): Boolean {
        Gpu.ensureContext()
        if (window == EGL14.EGL_NO_SURFACE) window = Gpu.createWindow(surface)
        if (!Gpu.makeCurrent(window)) return false
        val start = System.nanoTime()
        var current = target
        if (current == null || current.width != width || current.height != height ||
            current.generation != Gpu.generation
        ) {
            current?.let(Gpu::delete)
            current = Gpu.Target(width, height)
            target = current
        }
        Gpu.draw(current, pose, assets, art)
        if (measure) {
            glFinish()
            lastDrawNanos = System.nanoTime() - start
        }
        var error = glGetError()
        while (error != GL_NO_ERROR) {
            Log.e(TAG, "GL error 0x${error.toString(16)}")
            errors++
            error = glGetError()
        }
        if (!Gpu.swap(window)) return false
        frames++
        return true
    }
}

private const val TAG = "Typeball"
private const val CAMERA_DISTANCE = 8.22f
private const val SUPERSAMPLE = 2

/** The shared GL thread, context and resources. Everything but [handler] is confined to it. */
private object Gpu {
    val handler = Handler(HandlerThread("typeball-gl").apply { start() }.looper)

    private val display by lazy {
        EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY).also { check(EGL14.eglInitialize(it, null, 0, null, 0)) }
    }
    private val config: EGLConfig by lazy {
        val attributes = intArrayOf(
            EGL14.EGL_RENDERABLE_TYPE, 0x40, // EGL_OPENGL_ES3_BIT
            EGL14.EGL_SURFACE_TYPE, EGL14.EGL_WINDOW_BIT,
            EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8, EGL14.EGL_BLUE_SIZE, 8, EGL14.EGL_ALPHA_SIZE, 8,
            EGL14.EGL_NONE,
        )
        val found = arrayOfNulls<EGLConfig>(1)
        val count = IntArray(1)
        check(EGL14.eglChooseConfig(display, attributes, 0, found, 0, 1, count, 0) && count[0] > 0) { "No EGL config" }
        found[0]!!
    }
    private var context: EGLContext = EGL14.EGL_NO_CONTEXT
    var generation = 0
        private set

    private var scene = 0
    private var downsample = 0
    private val textures = HashMap<String, Int>()
    private val meshes = HashMap<String, Mesh>()

    private class Mesh(val array: Int, val indices: Int)

    fun ensureContext() {
        if (context != EGL14.EGL_NO_CONTEXT) return
        val attributes = intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 3, EGL14.EGL_NONE)
        context = EGL14.eglCreateContext(display, config, EGL14.EGL_NO_CONTEXT, attributes, 0)
        check(context != EGL14.EGL_NO_CONTEXT) { "No GLES 3.0 context: ${EGL14.eglGetError()}" }
        generation++
    }

    fun createWindow(surface: SurfaceTexture): EGLSurface =
        EGL14.eglCreateWindowSurface(display, config, surface, intArrayOf(EGL14.EGL_NONE), 0)
            .also { check(it != EGL14.EGL_NO_SURFACE) { "No window surface: ${EGL14.eglGetError()}" } }

    fun makeCurrent(window: EGLSurface) = EGL14.eglMakeCurrent(display, window, window, context)

    fun preload(assets: AssetManager, art: String, wheels: List<TypeWheel>) {
        try {
            ensureContext()
            if (!EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, context)) return
            for (wheel in wheels) {
                texture(assets, "$art/typeball-${wheel.rawValue}-occlusion.png", color = false, repeat = false)
                mesh(assets, "$art/typeball-${wheel.rawValue}.bin")
            }
        } catch (error: Exception) {
            Log.w("Typeball", "Typeball preload failed", error)
        }
    }

    fun swap(window: EGLSurface) = EGL14.eglSwapBuffers(display, window)

    fun release(window: EGLSurface, target: Target?) {
        if (window == EGL14.EGL_NO_SURFACE) return
        if (target != null && target.generation == generation && makeCurrent(window)) delete(target)
        EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
        EGL14.eglDestroySurface(display, window)
    }

    /** Forgets the context and every object in it. */
    fun reset() {
        EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
        if (context != EGL14.EGL_NO_CONTEXT) EGL14.eglDestroyContext(display, context)
        context = EGL14.EGL_NO_CONTEXT
        scene = 0
        downsample = 0
        textures.clear()
        meshes.clear()
    }

    fun destroyContextForTest() {
        EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
        EGL14.eglDestroyContext(display, context)
    }

    /** 4x multisampled sRGB target at twice the view size, resolved into [color]. */
    class Target(val width: Int, val height: Int) {
        val generation = Gpu.generation
        val framebuffers = IntArray(2)
        val buffers = IntArray(2)
        val color = IntArray(1)

        init {
            val w = width * SUPERSAMPLE
            val h = height * SUPERSAMPLE
            glGenFramebuffers(2, framebuffers, 0)
            glGenRenderbuffers(2, buffers, 0)
            glGenTextures(1, color, 0)

            glBindFramebuffer(GL_FRAMEBUFFER, framebuffers[0])
            for ((index, format) in intArrayOf(GL_SRGB8_ALPHA8, GL_DEPTH_COMPONENT24).withIndex()) {
                glBindRenderbuffer(GL_RENDERBUFFER, buffers[index])
                glRenderbufferStorageMultisample(GL_RENDERBUFFER, 4, format, w, h)
                val attachment = if (index == 0) GL_COLOR_ATTACHMENT0 else GL_DEPTH_ATTACHMENT
                glFramebufferRenderbuffer(GL_FRAMEBUFFER, attachment, GL_RENDERBUFFER, buffers[index])
            }
            check(glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE) { "Multisample target" }

            glBindTexture(GL_TEXTURE_2D, color[0])
            glTexStorage2D(GL_TEXTURE_2D, 1, GL_SRGB8_ALPHA8, w, h)
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR)
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR)
            glBindFramebuffer(GL_FRAMEBUFFER, framebuffers[1])
            glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, color[0], 0)
            check(glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE) { "Resolve target" }
        }
    }

    fun delete(target: Target) {
        if (target.generation != generation) return
        glDeleteFramebuffers(2, target.framebuffers, 0)
        glDeleteRenderbuffers(2, target.buffers, 0)
        glDeleteTextures(1, target.color, 0)
    }

    fun draw(target: Target, pose: TypeballFrame, assets: AssetManager, art: String) {
        if (scene == 0) {
            scene = program(SCENE_VERTEX, SCENE_FRAGMENT)
            downsample = program(FULLSCREEN_VERTEX, DOWNSAMPLE_FRAGMENT)
        }
        val wheel = pose.wheel.rawValue
        // Loaded (and cached) before any state is bound: uploads change the bindings.
        val maps = listOf(
            "satinStudio" to "satin", "frostStudio" to "face", "bevelStudio" to "edge",
            "glassStudio" to "optic", "grainField" to "grain", "dieVisibility" to "$wheel-occlusion",
        ).map { (uniform, name) ->
            val color = name != "grain" && !name.endsWith("occlusion")
            uniform to texture(assets, "$art/typeball-$name.png", color, repeat = name == "grain")
        }
        val mount = texture(assets, "$art/typeball-loupe.png", color = false, repeat = false)
        val shell = mesh(assets, "$art/typeball-shell.bin")
        val dies = mesh(assets, "$art/typeball-$wheel.bin")

        // carriagePivot: translate, then pitch. ballNode: spin about its own polar axis.
        val model = FloatArray(16)
        Matrix.setIdentityM(model, 0)
        Matrix.translateM(model, 0, 0f, pose.offsetY, pose.offsetZ)
        Matrix.rotateM(model, 0, Math.toDegrees(pose.pitch.toDouble()).toFloat(), 1f, 0f, 0f)
        Matrix.rotateM(model, 0, Math.toDegrees(pose.spin.toDouble()).toFloat(), 0f, 1f, 0f)
        val projection = FloatArray(16)
        val half = Keybed.cameraSpan / 2
        val halfWidth = half * target.width / target.height
        Matrix.orthoM(projection, 0, -halfWidth, halfWidth, -half, half, 0.5f, 20f)

        glBindFramebuffer(GL_FRAMEBUFFER, target.framebuffers[0])
        glViewport(0, 0, target.width * SUPERSAMPLE, target.height * SUPERSAMPLE)
        glDisable(GL_DITHER)
        glEnable(GL_DEPTH_TEST)
        glEnable(GL_CULL_FACE)
        glClearColor(0f, 0f, 0f, 0f)
        glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
        glUseProgram(scene)
        maps.forEachIndexed { unit, (uniform, id) ->
            glActiveTexture(GL_TEXTURE0 + unit)
            glBindTexture(GL_TEXTURE_2D, id)
            glUniform1i(glGetUniformLocation(scene, uniform), unit)
        }
        glUniformMatrix4fv(glGetUniformLocation(scene, "model"), 1, false, model, 0)
        glUniformMatrix4fv(glGetUniformLocation(scene, "projection"), 1, false, projection, 0)
        glUniform4f(
            glGetUniformLocation(scene, "pose"),
            pose.spin, pose.pitch, -pose.offsetY, CAMERA_DISTANCE - pose.offsetZ,
        )
        glUniform1f(glGetUniformLocation(scene, "selectedSlot"), pose.slot.toFloat())
        glUniform1f(glGetUniformLocation(scene, "inkAmount"), pose.ink)
        // The second instance projects the same mesh directly into the aperture.
        // It gets the full MSAA and supersampling budget, even at 2.2x.
        glUniform1f(glGetUniformLocation(scene, "axisY"), pose.loupeY ?: 0f)
        val instances = if (pose.loupeY == null) 1 else 2
        for (mesh in listOf(shell, dies)) {
            glBindVertexArray(mesh.array)
            glDrawElementsInstanced(GL_TRIANGLES, mesh.indices, GL_UNSIGNED_SHORT, 0, instances)
        }
        glBindVertexArray(0)

        glBindFramebuffer(GL_READ_FRAMEBUFFER, target.framebuffers[0])
        glBindFramebuffer(GL_DRAW_FRAMEBUFFER, target.framebuffers[1])
        val w = target.width * SUPERSAMPLE
        val h = target.height * SUPERSAMPLE
        glBlitFramebuffer(0, 0, w, h, 0, 0, w, h, GL_COLOR_BUFFER_BIT, GL_NEAREST)
        glInvalidateFramebuffer(GL_READ_FRAMEBUFFER, 2, intArrayOf(GL_COLOR_ATTACHMENT0, GL_DEPTH_ATTACHMENT), 0)

        glBindFramebuffer(GL_FRAMEBUFFER, 0)
        glViewport(0, 0, target.width, target.height)
        glDisable(GL_DEPTH_TEST)
        glDisable(GL_CULL_FACE)
        glUseProgram(downsample)
        glActiveTexture(GL_TEXTURE0)
        glBindTexture(GL_TEXTURE_2D, target.color[0])
        glActiveTexture(GL_TEXTURE1)
        glBindTexture(GL_TEXTURE_2D, mount)
        glUniform1i(glGetUniformLocation(downsample, "mount"), 1)
        val scale = target.height / Keybed.cameraSpan
        glUniform2f(
            glGetUniformLocation(downsample, "loupe"),
            if (pose.loupeY == null) 0f else scale / Keybed.elementRadius,
            (pose.loupeY ?: 0f) * scale,
        )
        glDrawArrays(GL_TRIANGLES, 0, 3)
    }

    private fun texture(assets: AssetManager, path: String, color: Boolean, repeat: Boolean): Int =
        textures.getOrPut(path) {
            val options = BitmapFactory.Options().apply {
                inScaled = false
                inPreferredConfig = Bitmap.Config.ARGB_8888
            }
            val bitmap = assets.open(path).use { BitmapFactory.decodeStream(it, null, options) }
                ?: error("Cannot decode $path")
            check(bitmap.config == Bitmap.Config.ARGB_8888) { "$path: ${bitmap.config}" }
            val pixels = ByteBuffer.allocateDirect(bitmap.byteCount)
            bitmap.copyPixelsToBuffer(pixels)
            pixels.rewind()
            val id = IntArray(1)
            glGenTextures(1, id, 0)
            glBindTexture(GL_TEXTURE_2D, id[0])
            glTexImage2D(
                GL_TEXTURE_2D, 0, if (color) GL_SRGB8_ALPHA8 else GL_RGBA8,
                bitmap.width, bitmap.height, 0, GL_RGBA, GL_UNSIGNED_BYTE, pixels,
            )
            // Studio probes: single level. Data maps and the premultiplied mount: trilinear.
            if (!color) glGenerateMipmap(GL_TEXTURE_2D)
            val wrap = if (repeat) GL_REPEAT else GL_CLAMP_TO_EDGE
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, wrap)
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, wrap)
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, if (color) GL_LINEAR else GL_LINEAR_MIPMAP_LINEAR)
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR)
            bitmap.recycle()
            id[0]
        }

    // uint32 vertex count, 8 floats per vertex (position, normal, uv), uint16 triangles.
    private fun mesh(assets: AssetManager, path: String): Mesh = meshes.getOrPut(path) {
        val bytes = assets.open(path).use { it.readBytes() }
        check(bytes.size >= 4) { "Bad mesh $path" }
        val data = ByteBuffer.allocateDirect(bytes.size).order(ByteOrder.LITTLE_ENDIAN).put(bytes)
        val count = data.getInt(0)
        val start = 4 + count.toLong() * 32
        check(count in 1..65535 && start < bytes.size && (bytes.size - start) % 6 == 0L) { "Bad mesh $path" }
        val array = IntArray(1)
        val buffers = IntArray(2)
        glGenVertexArrays(1, array, 0)
        glGenBuffers(2, buffers, 0)
        check(array[0] != 0 && buffers.all { it != 0 }) { "VAO/VBO creation failed for $path" }
        glBindVertexArray(array[0])
        glBindBuffer(GL_ARRAY_BUFFER, buffers[0])
        data.position(4)
        glBufferData(GL_ARRAY_BUFFER, count * 32, data, GL_STATIC_DRAW)
        for ((location, size) in intArrayOf(3, 3, 2).withIndex()) {
            glEnableVertexAttribArray(location)
            glVertexAttribPointer(location, size, GL_FLOAT, false, 32, location * 12)
        }
        glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, buffers[1])
        data.position(start.toInt())
        glBufferData(GL_ELEMENT_ARRAY_BUFFER, bytes.size - start.toInt(), data, GL_STATIC_DRAW)
        glBindVertexArray(0)
        Mesh(array[0], (bytes.size - start.toInt()) / 2)
    }

    private fun program(vertex: String, fragment: String): Int {
        val program = glCreateProgram()
        for ((type, source) in listOf(GL_VERTEX_SHADER to vertex, GL_FRAGMENT_SHADER to fragment)) {
            val shader = glCreateShader(type)
            glShaderSource(shader, source)
            glCompileShader(shader)
            val status = IntArray(1)
            glGetShaderiv(shader, GL_COMPILE_STATUS, status, 0)
            check(status[0] == GL_TRUE) { glGetShaderInfoLog(shader) }
            glAttachShader(program, shader)
            glDeleteShader(shader)
        }
        glLinkProgram(program)
        val status = IntArray(1)
        glGetProgramiv(program, GL_LINK_STATUS, status, 0)
        check(status[0] == GL_TRUE) { glGetProgramInfoLog(program) }
        return program
    }
}

private val SCENE_VERTEX = """#version 300 es
layout(location = 0) in vec3 position;
layout(location = 1) in vec3 normal;
layout(location = 2) in vec2 texcoord;
uniform mat4 model;
uniform mat4 projection;
uniform float axisY;
out vec3 vPosition;
centroid out vec3 vNormal;
centroid out vec2 vDie;
flat out highp int magnified;
out vec2 lensPoint;
void main() {
    // The camera sits on +z looking at the origin, so view space is a translation.
    vPosition = (model * vec4(position, 1.0)).xyz - vec3(0.0, 0.0, $CAMERA_DISTANCE);
    vNormal = mat3(model) * normal;
    vDie = texcoord;
    vec3 projected = vPosition;
    lensPoint = vec2(0.0);
    magnified = gl_InstanceID;
    if (magnified == 1) {
        // Invert the asphere's radial map from Cradle/magnifier.py in design points.
        vec2 center = vec2(0.0, axisY);
        vec2 ideal = (vPosition.xy - center) * 2.2 * ${Keybed.elementRadius};
        float q = min(length(ideal) / 14.55, 1.056);
        float t = q / (1.0 + 0.056 * q*q*q*q);
        lensPoint = ideal / (1.0 + 0.056 * t*t*t*t);
        projected.xy = center + lensPoint / ${Keybed.elementRadius};
        // Put the magnified copy in front of the entire original depth range.
        projected.z += 3.0;
    }
    gl_Position = projection * vec4(projected, 1.0);
}
"""

// The studio maps are decoded to linear light. The sRGB render target encodes the result.
private const val SCENE_FRAGMENT = """#version 300 es
precision highp float;
uniform sampler2D satinStudio;
uniform sampler2D glassStudio;
uniform sampler2D frostStudio;
uniform sampler2D bevelStudio;
uniform sampler2D dieVisibility;
uniform sampler2D grainField;
uniform float selectedSlot;
uniform float inkAmount;
uniform vec4 pose;
in vec3 vPosition;
centroid in vec3 vNormal;
centroid in vec2 vDie;
flat in highp int magnified;
in vec2 lensPoint;
out vec4 result;

void main() {
    // The cut falls under the opaque inner baffle of the Blender mount.
    if (dot(lensPoint, lensPoint) > 14.12 * 14.12) discard;
    vec2 glassUV = 0.5 + lensPoint * vec2(1.0, -1.0) / 32.0;
    if (magnified == 1 && selectedSlot < 0.0) {
        // A resting lens reflects the studio without leaking the parked glyph.
        vec3 glass = textureLod(glassStudio, glassUV, 0.0).rgb;
        vec2 q = lensPoint / 14.12;
        vec3 steel = textureLod(satinStudio, 0.5 + q * vec2(0.38, -0.38), 0.0).rgb;
        vec3 reflection = glass * vec3(0.15, 0.25, 0.35) + 0.58 * steel;
        reflection += 1.2 * max(glass - 0.34, vec3(0.0));
        result = vec4(reflection, 1.0);
        return;
    }
    vec2 die = vDie;
    vec3 n = normalize(vNormal);

    // Undo the view and carriage transforms so the grain stays on the metal.
    vec3 p = vPosition + vec3(0.0, pose.z, pose.w);
    vec3 north = vec3(0.0, cos(pose.y), sin(pose.y));
    float z = dot(p, vec3(0.0, -north.z, north.y));
    vec3 local = vec3(p.x * cos(pose.x) - z * sin(pose.x), dot(p, north),
                      p.x * sin(pose.x) + z * cos(pose.x));
    // Two oblique planes avoid a cylindrical seam at the poles. Mip filtering
    // keeps the fine pits stable as the die moves through the highlight.
    vec3 grit = texture(grainField, (local.xy + local.z * vec2(0.73, -0.41)) * 2.66).rgb
              + texture(grainField, (local.yz + local.x * vec2(-0.51, 0.68)) * 2.21).rgb - 1.0;
    vec3 vis = texture(dieVisibility, die + vec2(10.0, 0.0)).rgb;
    // View-normal MatCaps from scripts/bake-typeball-metal.py. Keep the
    // surface texture in object space and its reflection in camera space.
    vec3 up = normalize(p);
    vec3 key = normalize(vec3(-0.36, 0.55, 0.76));
    float lean = length(n - up);
    float grain = die.x >= 0.0 ? 0.065 : 0.026;
    vec3 micro = normalize(n + grain * grit);
    vec2 disc = micro.xy;
    disc *= min(1.0, 0.977 / max(0.001, length(disc)));
    vec2 uv = 0.5 + vec2(0.48, -0.48) * disc;
    vec3 color;
    if (die.x >= 0.0) {
        // A blasted face, polished bevel and occluded foot on the same raised die.
        vec3 frost = texture(frostStudio, uv).rgb;
        vec3 bevel = texture(bevelStudio, uv).rgb;
        float tall = smoothstep(0.03, 0.92, die.y);
        float shoulder = smoothstep(0.72, 0.90, die.y) * (1.0 - smoothstep(0.94, 1.0, die.y));
        float light = max(0.0, dot(n, key));
        // Dark recessed foot, warm nickel face and a narrow light-facing chamfer.
        vec3 wall = bevel * (0.05 + 0.68 * tall) + 0.018 * tall * light;
        wall += shoulder * (0.025 + 0.63 * light * light);
        float face = smoothstep(0.945, 0.998, die.y);
        vec3 nickel = frost * (0.92 + 0.15 * light);
        color = mix(wall, nickel, face);
        // Carbon ink still has a grazing highlight and a raised, bevelled edge.
        float ink = (1.0 - step(0.5, abs(die.x - selectedSlot))) * inkAmount;
        vec3 carbon = vec3(0.006, 0.005, 0.004) + 0.017 * bevel + shoulder * 0.085 * light;
        color = mix(color, carbon, ink);
    } else if (die.x < -3.5 && die.x > -6.0) {
        color = die.x < -4.5 ? texture(bevelStudio, uv).rgb * 0.68 : vec3(0.005);
    } else if (die.x < -2.5 && die.x > -6.0) {
        float r = length(local.xz);
        vec3 steel = texture(bevelStudio, uv).rgb;
        // Turned finish: the streak faces the viewer whatever the ball's spin.
        float front = dot(vec2(p.x, z), vec2(-0.33, 0.944)) / max(0.001, r);
        float streak = pow(max(0.0, front), 3.0) + 0.35 * pow(max(0.0, -front), 4.0);
        steel = (0.22 + 0.25 * steel + 0.79 * streak * smoothstep(0.23, 0.36, r)) * vec3(0.79, 0.74, 0.65);
        steel *= 1.0 - 0.84 * smoothstep(0.488, 0.508, r);
        float edge = smoothstep(0.235, 0.25, r) * (1.0 - smoothstep(0.25, 0.268, r));
        color = mix(texture(satinStudio, uv).rgb * 0.48 + 0.008, steel, smoothstep(0.25, 0.26, r)) * (1.0 - 0.6 * edge);
    } else if (die.x < -1.5 && die.x > -6.0) {
        color = texture(satinStudio, uv).rgb
              * mix(0.10, 0.55, smoothstep(0.93, 0.95, -local.y / length(p))) + 0.004;
    } else {
        color = texture(satinStudio, uv).rgb;
        // Keep the impression legible against a light reflected field. The
        // edges of the panels still roll into blue steel under the lens.
        if (magnified == 1) {
            vec3 reflected = textureLod(glassStudio, glassUV, 0.0).rgb;
            float smoothPanel = 1.0 - smoothstep(0.035, 0.26, lean);
            color = mix(color, reflected * vec3(1.05, 1.16, 1.24), smoothPanel * 0.86);
        }
        // A shallow rolled lip catches the upper-left softbox. Deep grooves
        // stay dark, without a bright outline on both sides of every seam.
        float roll = dot(n - up, key);
        color += smoothstep(0.07, 0.49, roll) * (color * 0.32 + 0.16);
        color *= 1.0 - 0.76 * smoothstep(0.07, 0.40, lean) * (1.0 - smoothstep(-0.08, 0.10, roll));
        if (die.x < -6.0) {
            vec3 east = normalize(cross(north, n));
            vec2 light = vec2(dot(key, east), dot(key, cross(n, east)));
            float blocked = clamp(vis.r + 1.1 * dot(vis.gb - 0.5, light), 0.0, 1.0);
            color *= 0.16 + 0.84 * pow(1.0 - blocked, 2.1);
        }
    }
    // The lower seat and fork hide part of the light. Stay in carriage
    // space while the engraved panels rotate through the contact area.
    vec2 seat = vPosition.xy;
    float rim = smoothstep(0.70, 0.99, abs(seat.x)) * (1.0 - smoothstep(-0.36, 0.08, seat.y));
    float base = 1.0 - smoothstep(-0.95, -0.48, seat.y);
    result = vec4(color * (1.0 - 0.32 * rim - 0.40 * base) * (1.0 + grain * 2.3 * grit.z), 1.0);
}
"""

private const val FULLSCREEN_VERTEX = """#version 300 es
void main() {
    gl_Position = vec4(vec2(gl_VertexID == 1 ? 3.0 : -1.0, gl_VertexID == 2 ? 3.0 : -1.0), 0.0, 1.0);
}
"""

// Downsample the 2x render in display space before compositing the lens mount.
private const val DOWNSAMPLE_FRAGMENT = """#version 300 es
precision highp float;
uniform highp sampler2D source;
uniform sampler2D mount; // premultiplied sRGB, transparent through the aperture
uniform vec2 loupe;      // pixels per design point, optical axis lift in pixels
out vec4 result;
vec4 stored(vec4 c) {
    // MSAA resolves coverage in linear light. Encode straight RGB before
    // premultiplying for Android, or the silhouette grows a bright fringe.
    vec3 rgb = c.rgb / max(c.a, 0.001);
    vec3 encoded = mix(rgb * 12.92, 1.055 * pow(rgb, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, rgb));
    return vec4(encoded * c.a, c.a);
}
vec4 downsample() {
    ivec2 at = ivec2(gl_FragCoord.xy) * 2;
    return 0.25 * (stored(texelFetch(source, at, 0)) + stored(texelFetch(source, at + ivec2(1, 0), 0))
                 + stored(texelFetch(source, at + ivec2(0, 1), 0)) + stored(texelFetch(source, at + ivec2(1), 0)));
}
void main() {
    result = downsample();
    if (loupe.x == 0.0) return;
    vec2 size = vec2(textureSize(source, 0)) * 0.5;
    vec2 center = size * 0.5 + vec2(0.0, loupe.y);
    vec2 p = (gl_FragCoord.xy - center) / loupe.x;
    // Keep the two screws seated on the carriage as the bridge tilts upward.
    p.y += max(loupe.y, 0.0) / loupe.x * smoothstep(16.5, 25.0, abs(p.x));
    vec2 uv = vec2(0.5) + p / vec2(64.0, -40.0);
    if (abs(p.y) > 19.3 || abs(p.x) > 30.5) return;
    // The retaining ring is less than two pixels wide at phone scale.
    // Sample its 8 px/pt artwork over each quarter-pixel footprint.
    float lod = max(0.0, log2(4.0 / loupe.x));
    vec2 delta = 0.25 / (vec2(64.0, 40.0) * loupe.x);
    vec4 frame = 0.25 * (textureLod(mount, uv + delta, lod) + textureLod(mount, uv - delta, lod)
                       + textureLod(mount, uv + vec2(delta.x, -delta.y), lod)
                       + textureLod(mount, uv + vec2(-delta.x, delta.y), lod));
    // Seat the retaining ring on the sphere. Keep all shadows inside the
    // premultiplied silhouette, including during a wheel exchange.
    float radius = length(p);
    float shadow = 1.0 - smoothstep(16.4, 18.4, length(p - vec2(0.45, -0.8)));
    result.rgb *= 1.0 - 0.37 * shadow * smoothstep(14.4, 16.0, radius);
    float sheen = dot(p, vec2(-0.042, 0.045));
    frame.rgb = min(vec3(frame.a), frame.rgb * (0.87 + 0.28 * clamp(sheen, -1.0, 1.0)));
    result = frame + (1.0 - frame.a) * result;
}
"""
