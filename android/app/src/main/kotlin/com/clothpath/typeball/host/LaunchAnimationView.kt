package com.clothpath.typeball.host

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.BitmapFactory
import android.graphics.SurfaceTexture
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.util.Log
import android.view.Gravity
import android.view.Surface
import android.view.TextureView
import android.widget.FrameLayout
import android.widget.ImageView
import com.clothpath.typeball.R
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * LaunchAnimationViewController as an overlay: the poster first, the video on top once it
 * draws, and [finish] on the end, any failure or after 5 s.
 */
class LaunchAnimationView(context: Context, private var onFinish: (() -> Unit)?, asset: String = "LaunchAnimation.mp4") :
    FrameLayout(context), TextureView.SurfaceTextureListener {

    private var player: MediaPlayer? = null
    private var surface: Surface? = null
    private val video = TextureView(context)
    private val timeout = Runnable { finish() }
    private val source = asset

    init {
        setBackgroundColor(context.getColor(R.color.launch_background))
        // Nothing behind the launch screen takes touches.
        isClickable = true
        val poster = ImageView(context)
        poster.scaleType = ImageView.ScaleType.FIT_CENTER
        runCatching { context.assets.open("LaunchPoster.jpg").use(BitmapFactory::decodeStream) }
            .getOrNull()?.let(poster::setImageBitmap)
        addView(poster)
        // Transparent until the first frame, so the poster shows through instead of black.
        video.isOpaque = false
        video.alpha = 0f
        video.surfaceTextureListener = this
        addView(video, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT, Gravity.CENTER))
        postDelayed(timeout, 5000)
    }

    override fun onSurfaceTextureAvailable(texture: SurfaceTexture, width: Int, height: Int) {
        if (player != null || onFinish == null) return
        val output = Surface(texture)
        surface = output
        try {
            val media = MediaPlayer()
            player = media
            // Mixes with other audio and follows the ringer, like the ambient session.
            media.setAudioAttributes(
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
            )
            context.assets.openFd(source).use { media.setDataSource(it.fileDescriptor, it.startOffset, it.length) }
            media.setSurface(output)
            media.setOnVideoSizeChangedListener { _, w, h -> aspectFit(w, h) }
            media.setOnInfoListener { _, what, _ ->
                if (what == MediaPlayer.MEDIA_INFO_VIDEO_RENDERING_START) video.alpha = 1f
                false
            }
            media.setOnPreparedListener { it.start() }
            media.setOnCompletionListener { finish() }
            media.setOnErrorListener { _, _, _ ->
                finish()
                true
            }
            media.prepareAsync()
        } catch (e: Exception) {
            // IOException, IllegalState or a codec that cannot be configured.
            Log.w("LaunchAnimation", "Cannot play", e)
            post { finish() }
        }
    }

    private fun aspectFit(videoWidth: Int, videoHeight: Int) {
        if (videoWidth <= 0 || videoHeight <= 0 || width == 0) return
        val scale = min(width / videoWidth.toFloat(), height / videoHeight.toFloat())
        video.layoutParams = LayoutParams((videoWidth * scale).roundToInt(), (videoHeight * scale).roundToInt(), Gravity.CENTER)
    }

    override fun onSurfaceTextureSizeChanged(texture: SurfaceTexture, width: Int, height: Int) = Unit
    override fun onSurfaceTextureUpdated(texture: SurfaceTexture) = Unit
    override fun onSurfaceTextureDestroyed(texture: SurfaceTexture): Boolean {
        release()
        return true
    }

    fun finish() {
        val done = onFinish ?: return
        onFinish = null
        removeCallbacks(timeout)
        release()
        done()
    }

    override fun onDetachedFromWindow() {
        super.onDetachedFromWindow()
        removeCallbacks(timeout)
        release()
    }

    private fun release() {
        player?.release()
        player = null
        surface?.release()
        surface = null
    }

    companion object {
        private var hasStarted = false

        /** True once per process, and never when the system has animations removed. */
        fun shouldStart(): Boolean {
            if (hasStarted) return false
            hasStarted = true
            return ValueAnimator.areAnimatorsEnabled()
        }
    }
}
