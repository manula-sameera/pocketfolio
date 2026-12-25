package io.github.manulasameera.pocketfolio

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.util.Size
import android.view.View
import androidx.camera.core.AspectRatio
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageCaptureException
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.core.resolutionselector.AspectRatioStrategy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.File
import java.util.concurrent.Executors

/**
 * The camera used by the scanner: a live view, small frames for finding the page, and full-size photos.
 *
 * All three use the same 4:3 picture, so a place found in a frame is the same place in the photo.
 */
class ScanCamera(private val activity: Activity, messenger: BinaryMessenger) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE),
    MethodChannel.MethodCallHandler {

    companion object {
        const val VIEW_TYPE = "pocketfolio/camera_view"
        private const val PERMISSION_REQUEST = 7301
    }

    private val channel = MethodChannel(messenger, "pocketfolio/camera").also { it.setMethodCallHandler(this) }
    private val mainThread = ContextCompat.getMainExecutor(activity)
    private val analysisThread = Executors.newSingleThreadExecutor()

    private var permissionResult: MethodChannel.Result? = null
    private var provider: ProcessCameraProvider? = null
    private var camera: Camera? = null
    private var capture: ImageCapture? = null
    private var analysis: ImageAnalysis? = null
    private var view: CameraView? = null

    /** Dart asks for one frame at a time, so slow phones skip frames and never fall behind. */
    @Volatile
    private var frameWanted = false

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "requestPermission" -> requestPermission(result)
            "nextFrame" -> {
                matchScreen()
                frameWanted = true
                result.success(null)
            }
            "takePhoto" -> takePhoto(result)
            "setTorch" -> {
                camera?.cameraControl?.enableTorch(call.arguments == true)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun requestPermission(result: MethodChannel.Result) {
        val granted = ContextCompat.checkSelfPermission(activity, Manifest.permission.CAMERA)
        if (granted == PackageManager.PERMISSION_GRANTED) {
            result.success(true)
            return
        }
        permissionResult?.success(false)
        permissionResult = result
        ActivityCompat.requestPermissions(activity, arrayOf(Manifest.permission.CAMERA), PERMISSION_REQUEST)
    }

    fun onPermissionResult(requestCode: Int, grantResults: IntArray) {
        if (requestCode != PERMISSION_REQUEST) return
        permissionResult?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        permissionResult = null
    }

    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val created = CameraView(PreviewView(context))
        view = created
        start(created)
        return created
    }

    private inner class CameraView(val preview: PreviewView) : PlatformView {
        init {
            // This mode draws into a texture, which Flutter can place under its own widgets.
            preview.implementationMode = PreviewView.ImplementationMode.COMPATIBLE
            preview.scaleType = PreviewView.ScaleType.FIT_CENTER
        }

        override fun getView(): View = preview

        override fun dispose() {
            // A new view may already have replaced this one.
            if (this@ScanCamera.view === this) stop()
        }
    }

    private fun start(target: CameraView) {
        val future = ProcessCameraProvider.getInstance(activity)
        future.addListener({
            if (view !== target) return@addListener
            try {
                val cameras = future.get()
                provider = cameras
                bind(cameras, target.preview)
                channel.invokeMethod("ready", camera?.cameraInfo?.hasFlashUnit() == true)
            } catch (error: Exception) {
                channel.invokeMethod("failed", error.message)
            }
        }, mainThread)
    }

    private fun bind(cameras: ProcessCameraProvider, previewView: PreviewView) {
        val fourByThree = AspectRatioStrategy(AspectRatio.RATIO_4_3, AspectRatioStrategy.FALLBACK_RULE_AUTO)
        val preview = Preview.Builder()
            .setResolutionSelector(ResolutionSelector.Builder().setAspectRatioStrategy(fourByThree).build())
            .build()
        preview.surfaceProvider = previewView.surfaceProvider

        val small = ResolutionStrategy(Size(640, 480), ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER)
        val analysis = ImageAnalysis.Builder()
            .setResolutionSelector(
                ResolutionSelector.Builder().setAspectRatioStrategy(fourByThree).setResolutionStrategy(small).build(),
            )
            .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
            .build()
        analysis.setAnalyzer(analysisThread, ::sendFrame)

        val photos = ImageCapture.Builder()
            .setCaptureMode(ImageCapture.CAPTURE_MODE_MAXIMIZE_QUALITY)
            .setResolutionSelector(
                ResolutionSelector.Builder()
                    .setAspectRatioStrategy(fourByThree)
                    .setResolutionStrategy(ResolutionStrategy.HIGHEST_AVAILABLE_STRATEGY)
                    .build(),
            )
            .build()

        cameras.unbindAll()
        camera = cameras.bindToLifecycle(
            activity as LifecycleOwner,
            CameraSelector.DEFAULT_BACK_CAMERA,
            preview,
            analysis,
            photos,
        )
        capture = photos
        this.analysis = analysis
    }

    /** The screen may turn to portrait just after the camera opens. Frames and photos must turn with it. */
    private fun matchScreen() {
        val rotation = view?.preview?.display?.rotation ?: return
        analysis?.targetRotation = rotation
        capture?.targetRotation = rotation
    }

    /** Sends the brightness of each point, which is the first plane of the picture. */
    private fun sendFrame(image: ImageProxy) {
        image.use {
            if (!frameWanted) return
            frameWanted = false
            val plane = it.planes[0]
            val bytes = ByteArray(plane.buffer.remaining())
            plane.buffer.get(bytes)
            val frame = mapOf(
                "bytes" to bytes,
                "width" to it.width,
                "height" to it.height,
                "rowStride" to plane.rowStride,
                "rotation" to it.imageInfo.rotationDegrees,
            )
            mainThread.execute { channel.invokeMethod("frame", frame) }
        }
    }

    private fun takePhoto(result: MethodChannel.Result) {
        val photos = capture
        if (photos == null) {
            result.error("not_ready", "The camera is not ready.", null)
            return
        }
        matchScreen()
        val file = File.createTempFile("scan", ".jpg", activity.cacheDir)
        val options = ImageCapture.OutputFileOptions.Builder(file).build()
        photos.takePicture(options, mainThread, object : ImageCapture.OnImageSavedCallback {
            override fun onImageSaved(output: ImageCapture.OutputFileResults) = result.success(file.path)

            override fun onError(error: ImageCaptureException) {
                file.delete()
                result.error("capture_failed", error.message, null)
            }
        })
    }

    private fun stop() {
        provider?.unbindAll()
        view = null
        camera = null
        capture = null
        analysis = null
        frameWanted = false
    }

    fun close() {
        stop()
        channel.setMethodCallHandler(null)
        analysisThread.shutdown()
    }
}
