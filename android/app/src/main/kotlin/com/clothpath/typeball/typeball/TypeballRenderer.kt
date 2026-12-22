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
import com.clothpath.typeball.core.KeyboardPage
import com.clothpath.typeball.data.TypewriterSkin
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicBoolean

/** One immutable pose, handed from the main thread to the GL thread. */
internal data class TypeballFrame(
    val page: KeyboardPage,
    val spin: Float,
    val pitch: Float,
    val offsetY: Float,
    val offsetZ: Float,
    val ink: Float,
    val slot: Int,
)

/**
 * Draws one element on the shared GL thread, only when its pose or surface changes.
 * The EGL context and the uploaded meshes and maps live for the whole process, so
 * showing the keyboard again only creates a window surface.
 */
internal class TypeballRenderer(
    private val assets: AssetManager,
    private val skin: TypewriterSkin,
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
    fun loseContextForTest() {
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
        Gpu.draw(current, pose, assets, skin)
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
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST)
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST)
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

    fun draw(target: Target, pose: TypeballFrame, assets: AssetManager, skin: TypewriterSkin) {
        if (scene == 0) {
            scene = program(SCENE_VERTEX, SCENE_FRAGMENT)
            downsample = program(FULLSCREEN_VERTEX, DOWNSAMPLE_FRAGMENT)
        }
        val page = pose.page.name.lowercase()
        // Loaded (and cached) before any state is bound: uploads change the bindings.
        val maps = listOf(
            "satinStudio" to "nickel", "frostStudio" to "frost", "bevelStudio" to "bevel",
            "recessStudio" to "recess", "blueStudio" to "enamel", "grainField" to "grain",
            "dieVisibility" to "$page-occlusion",
        ).map { (uniform, name) ->
            val color = name != "grain" && !name.endsWith("occlusion")
            uniform to texture(assets, skin.artwork("typeball-$name", "png"), color, repeat = name == "grain")
        }
        val shell = mesh(assets, skin.artwork("typeball-shell", "bin"))
        val dies = mesh(assets, skin.artwork("typeball-$page", "bin"))

        // carriagePivot: translate, then pitch. ballNode: spin about its own polar axis.
        val model = FloatArray(16)
        Matrix.setIdentityM(model, 0)
        Matrix.translateM(model, 0, 0f, pose.offsetY, pose.offsetZ)
        Matrix.rotateM(model, 0, Math.toDegrees(pose.pitch.toDouble()).toFloat(), 1f, 0f, 0f)
        Matrix.rotateM(model, 0, Math.toDegrees(pose.spin.toDouble()).toFloat(), 0f, 1f, 0f)
        val projection = FloatArray(16)
        val half = com.clothpath.typeball.core.SelectricLayout.Keybed.cameraSpan / 2
        Matrix.orthoM(projection, 0, -half, half, -half, half, 0.5f, 20f)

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
        for (mesh in listOf(shell, dies)) {
            glBindVertexArray(mesh.array)
            glDrawElements(GL_TRIANGLES, mesh.indices, GL_UNSIGNED_SHORT, 0)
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
            // Studio probes: single level. Data maps: trilinear.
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
out vec3 vPosition;
out vec3 vNormal;
out vec2 vDie;
void main() {
    // The camera sits on +z looking at the origin, so view space is a translation.
    vPosition = (model * vec4(position, 1.0)).xyz - vec3(0.0, 0.0, $CAMERA_DISTANCE);
    vNormal = mat3(model) * normal;
    vDie = texcoord;
    gl_Position = projection * vec4(vPosition, 1.0);
}
"""

// The Metal surface modifier of SelectricElement.swift, line for line. Output is
// linear; the sRGB render target encodes it, as SceneKit's constant lighting does.
private const val SCENE_FRAGMENT = """#version 300 es
precision highp float;
uniform sampler2D satinStudio;
uniform sampler2D frostStudio;
uniform sampler2D bevelStudio;
uniform sampler2D recessStudio;
uniform sampler2D blueStudio;
uniform sampler2D dieVisibility;
uniform sampler2D grainField;
uniform float selectedSlot;
uniform float inkAmount;
uniform vec4 pose;
in vec3 vPosition;
in vec3 vNormal;
in vec2 vDie;
out vec4 result;
void main() {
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
    // Sampled outside the branches: implicit derivatives need uniform control flow.
    vec3 vis = texture(dieVisibility, die + vec2(10.0, 0.0)).rgb;
    float face = die.x >= 0.0 ? smoothstep(0.73, 0.93, die.y) : 0.0;
    float grain = die.x < -2.5 && die.x > -6.0 ? 0.013 : mix(0.033, 0.057, face);
    vec3 micro = normalize(n + grain * grit);
    // Orthographic Cycles probes occupy 96% of the map. Sample inside
    // their silhouette to avoid mixing in the transparent background.
    vec2 disc = micro.xy;
    disc *= min(1.0, 0.978 / max(0.001, length(disc)));
    vec2 uv = 0.5 + vec2(0.48, -0.48) * disc;
    vec3 color;
    if (die.x >= 0.0) {
        vec3 bevel = texture(bevelStudio, uv).rgb;
        vec3 frost = texture(frostStudio, uv).rgb;
        // The wall receives less light at the root. Only ink the top of the
        // chosen character, leaving its bevel and every other slot silver.
        // A vertical die edge also sees the adjacent nickel panel. Sample
        // its reflected fill from the underlying sphere, even at grazing angles.
        vec2 panelUV = 0.5 + vec2(0.46, -0.46) * normalize(p).xy;
        vec3 fill = texture(satinStudio, panelUV).rgb;
        vec3 wall = mix(bevel, fill, 0.42) * (0.63 + 0.37 * smoothstep(0.08, 0.84, die.y));
        float selected = 1.0 - step(0.5, abs(die.x - selectedSlot));
        vec3 ink = vec3(0.012, 0.010, 0.009) + 0.009 * frost;
        color = mix(wall, mix(frost, ink, selected * inkAmount), face);
    } else if (die.x < -6.0) {
        vec3 east = normalize(cross(north, n));
        vec3 key = normalize(vec3(-0.32, 0.46, 1.0));
        vec2 light = vec2(dot(key, east), dot(key, cross(n, east)));
        float blocked = clamp(vis.r + 1.1 * dot(vis.gb - 0.5, light), 0.0, 1.0);
        color = texture(satinStudio, uv).rgb * (0.43 + 0.57 * pow(1.0 - blocked, 1.30));
    } else if (die.x < -3.5) {
        color = die.x < -4.5 ? texture(blueStudio, uv).rgb * 0.51 : vec3(0.005);
    } else if (die.x < -2.5) {
        color = texture(blueStudio, uv).rgb;
    } else {
        color = die.x < -1.5 ? texture(recessStudio, uv).rgb * 0.65
                             : texture(satinStudio, uv).rgb;
    }
    // Satin nickel is darker than the raised type, including the blank bands.
    if (die.x < -6.0 || (die.x > -1.5 && die.x < 0.0)) {
        color *= mix(0.62, 0.56, smoothstep(-0.48, 0.4, p.y));
    }
    // The lower seat and fork hide part of the light. Stay in carriage
    // space while the engraved panels rotate through the contact area.
    vec2 seat = vPosition.xy;
    float rim = smoothstep(0.70, 0.99, abs(seat.x)) * (1.0 - smoothstep(-0.36, 0.08, seat.y));
    float base = 1.0 - smoothstep(-0.95, -0.48, seat.y);
    result = vec4(color * (1.0 - 0.18 * rim - 0.19 * base) * (1.0 + grain * 2.3 * grit.z), 1.0);
}
"""

private const val FULLSCREEN_VERTEX = """#version 300 es
void main() {
    gl_Position = vec4(vec2(gl_VertexID == 1 ? 3.0 : -1.0, gl_VertexID == 2 ? 3.0 : -1.0), 0.0, 1.0);
}
"""

// UIKit's compositing of a 2x supersampled layer: the premultiplied, sRGB-encoded
// samples are averaged as stored. texelFetch decodes, so encode again first.
private const val DOWNSAMPLE_FRAGMENT = """#version 300 es
precision highp float;
uniform highp sampler2D source;
out vec4 result;
vec4 stored(ivec2 at) {
    vec4 c = texelFetch(source, at, 0);
    return vec4(mix(c.rgb * 12.92, 1.055 * pow(c.rgb, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c.rgb)), c.a);
}
void main() {
    ivec2 at = ivec2(gl_FragCoord.xy) * 2;
    result = 0.25 * (stored(at) + stored(at + ivec2(1, 0)) + stored(at + ivec2(0, 1)) + stored(at + ivec2(1, 1)));
}
"""
