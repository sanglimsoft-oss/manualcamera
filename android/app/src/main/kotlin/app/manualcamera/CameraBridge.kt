package app.manualcamera

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.ImageFormat
import android.graphics.SurfaceTexture
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.camera2.CameraAccessException
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CameraMetadata
import android.hardware.camera2.CaptureFailure
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.CaptureResult
import android.hardware.camera2.DngCreator
import android.hardware.camera2.TotalCaptureResult
import android.hardware.camera2.params.ColorSpaceTransform
import android.hardware.camera2.params.OutputConfiguration
import android.hardware.camera2.params.RggbChannelVector
import android.hardware.camera2.params.SessionConfiguration
import android.media.ExifInterface
import android.media.Image
import android.media.ImageReader
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import android.util.Size
import android.view.OrientationEventListener
import android.view.Surface
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.util.concurrent.Executor
import java.util.concurrent.Executors

/** Camera2 behind the `app.manualcamera/camera` channel. */
class CameraBridge(
    private val activity: Activity,
    private val textures: TextureRegistry,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler, SensorEventListener {
    var volumeShutter = false

    private val manager = activity.getSystemService(Context.CAMERA_SERVICE) as CameraManager
    private val sensors = activity.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val main = Handler(Looper.getMainLooper())
    private val thread = HandlerThread("camera").apply { start() }
    private val handler = Handler(thread.looper)
    private val io = Executors.newSingleThreadExecutor()
    private var events: EventChannel.EventSink? = null
    private var permissionResult: MethodChannel.Result? = null
    private var deviceRotation = 0
    private var lastLevel = 0L

    private val orientation = object : OrientationEventListener(activity) {
        override fun onOrientationChanged(degrees: Int) {
            if (degrees != ORIENTATION_UNKNOWN) deviceRotation = (degrees + 45) / 90 * 90 % 360
        }
    }

    /** State of one open camera; touched on the camera thread only. */
    private class Open(val id: LensId, val raw: Boolean, val characteristics: CameraCharacteristics) {
        var device: CameraDevice? = null
        var session: CameraCaptureSession? = null
        var texture: TextureRegistry.SurfaceTextureEntry? = null
        var preview: Surface? = null
        var analysis: ImageReader? = null
        var still: ImageReader? = null
        var plan: Map<*, *> = emptyMap<Any, Any>()
        var transform: ColorSpaceTransform? = null
        var awaitingTransform = false
        var lastFrame = 0L
        var lastMeter = 0L
        var opening: MethodChannel.Result? = null
        var shot: Shot? = null
    }

    private class Shot(val result: MethodChannel.Result) {
        var image: Image? = null
        var metadata: CaptureResult? = null
        var orientation = 0
    }

    private var current: Open? = null

    init {
        MethodChannel(messenger, "app.manualcamera/camera").setMethodCallHandler(this)
        EventChannel(messenger, "app.manualcamera/events").setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink?) {
        events = sink
    }

    override fun onCancel(arguments: Any?) {
        events = null
    }

    private fun emit(event: Map<String, Any?>) {
        main.post { events?.success(event) }
    }

    private fun reply(result: MethodChannel.Result, value: Any?) {
        main.post { result.success(value) }
    }

    private fun fail(result: MethodChannel.Result, code: String, message: String? = null) {
        main.post { result.error(code, message, null) }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "permission" -> requestPermission(result)
            "lenses" -> handler.post {
                try {
                    reply(result, Lenses.all(manager))
                } catch (e: Exception) {
                    fail(result, "camera", e.message)
                }
            }
            "open" -> {
                val id = LensId.parse(call.argument<String>("id") ?: "0")
                val raw = call.argument<Boolean>("raw") == true
                activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                startSensors()
                // The texture registry must be used on the main thread.
                val texture = textures.createSurfaceTexture()
                handler.post { open(id, raw, texture, result) }
            }
            "apply" -> {
                val plan = call.argument<Map<String, Any>>("plan") ?: emptyMap()
                handler.post {
                    current?.plan = plan
                    applyPreview()
                    reply(result, null)
                }
            }
            "capture" -> {
                val plan = call.argument<Map<String, Any>>("plan") ?: emptyMap()
                handler.post { capture(plan, result) }
            }
            "close" -> {
                stopSensors()
                activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                handler.post {
                    close()
                    reply(result, null)
                }
            }
            "volumeShutter" -> {
                volumeShutter = call.argument<Boolean>("on") == true
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    fun onVolumeKey() = emit(mapOf("type" to "volume"))

    private fun granted(permission: String) =
        activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun requestPermission(result: MethodChannel.Result) {
        val wanted = mutableListOf(Manifest.permission.CAMERA)
        if (Build.VERSION.SDK_INT < 29) wanted.add(Manifest.permission.WRITE_EXTERNAL_STORAGE)
        val missing = wanted.filterNot(::granted)
        if (missing.isEmpty()) return result.success(true)
        if (permissionResult != null) return result.success(false)
        permissionResult = result
        activity.requestPermissions(missing.toTypedArray(), PERMISSION_REQUEST)
    }

    fun onPermissionResult(requestCode: Int) {
        if (requestCode != PERMISSION_REQUEST) return
        permissionResult?.success(granted(Manifest.permission.CAMERA))
        permissionResult = null
    }

    @SuppressLint("MissingPermission")
    private fun open(id: LensId, raw: Boolean, texture: TextureRegistry.SurfaceTextureEntry, result: MethodChannel.Result) {
        close()
        try {
            val characteristics = manager.getCameraCharacteristics(id.physical ?: id.logical)
            val state = Open(id, raw, characteristics)
            state.texture = texture
            state.opening = result
            current = state
            manager.openCamera(id.logical, object : CameraDevice.StateCallback() {
                override fun onOpened(camera: CameraDevice) {
                    if (current !== state) return camera.close()
                    state.device = camera
                    createSession(state)
                }

                override fun onDisconnected(camera: CameraDevice) {
                    camera.close()
                    lost(state, "in_use")
                }

                override fun onError(camera: CameraDevice, error: Int) {
                    camera.close()
                    val busy = error == CameraDevice.StateCallback.ERROR_CAMERA_IN_USE ||
                        error == CameraDevice.StateCallback.ERROR_MAX_CAMERAS_IN_USE
                    lost(state, if (busy) "in_use" else "camera")
                }
            }, handler)
        } catch (e: Exception) {
            val state = current
            if (state?.opening === result) {
                state.opening = null
                close()
            } else {
                main.post { texture.release() }
            }
            fail(result, codeOf(e), e.message)
        }
    }

    private fun codeOf(e: Exception) = when {
        e is SecurityException -> "permission"
        e is CameraAccessException && (e.reason == CameraAccessException.CAMERA_IN_USE ||
            e.reason == CameraAccessException.MAX_CAMERAS_IN_USE) -> "in_use"
        else -> "camera"
    }

    private fun lost(state: Open, code: String) {
        if (current !== state) return
        val opening = state.opening
        state.opening = null
        close()
        if (opening != null) fail(opening, code) else emit(mapOf("type" to "error", "code" to code))
    }

    private fun createSession(state: Open) {
        try {
            val device = state.device ?: return
            val map = state.characteristics.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)!!
            val format = if (state.raw) ImageFormat.RAW_SENSOR else ImageFormat.JPEG
            val stillSize = map.getOutputSizes(format).maxBy { it.width.toLong() * it.height }
            val previewSize = pick(map.getOutputSizes(SurfaceTexture::class.java)) { sizes ->
                sizes.filter { it.width <= 1920 }.maxByOrNull { it.width * it.height }
            }
            val analysisSize = pick(map.getOutputSizes(ImageFormat.YUV_420_888)) { sizes ->
                sizes.filter { it.width >= 320 }.minByOrNull { it.width * it.height }
            }
            val surfaceTexture = state.texture!!.surfaceTexture()
            surfaceTexture.setDefaultBufferSize(previewSize.width, previewSize.height)
            val preview = Surface(surfaceTexture)
            state.preview = preview
            val analysis = ImageReader.newInstance(analysisSize.width, analysisSize.height, ImageFormat.YUV_420_888, 2)
            analysis.setOnImageAvailableListener({ onFrame(state, it) }, handler)
            state.analysis = analysis
            val still = ImageReader.newInstance(stillSize.width, stillSize.height, format, 2)
            still.setOnImageAvailableListener({ reader ->
                val image = reader.acquireNextImage() ?: return@setOnImageAvailableListener
                val shot = state.shot
                if (shot == null) image.close() else {
                    shot.image = image
                    finishShot(state)
                }
            }, handler)
            state.still = still

            val surfaces = listOf(preview, analysis.surface, still.surface)
            val callback = object : CameraCaptureSession.StateCallback() {
                override fun onConfigured(session: CameraCaptureSession) {
                    if (current !== state) return
                    state.session = session
                    applyPreview()
                    val result = state.opening ?: return
                    state.opening = null
                    val turned = sensorOrientation(state) % 180 != 0
                    reply(result, mapOf(
                        "textureId" to state.texture!!.id(),
                        "width" to if (turned) previewSize.height else previewSize.width,
                        "height" to if (turned) previewSize.width else previewSize.height,
                        "lens" to Lenses.describe(manager, state.id),
                    ))
                }

                override fun onConfigureFailed(session: CameraCaptureSession) = lost(state, "camera")
            }
            if (Build.VERSION.SDK_INT >= 28) {
                val outputs = surfaces.map { surface ->
                    OutputConfiguration(surface).apply { state.id.physical?.let { setPhysicalCameraId(it) } }
                }
                val executor = Executor { handler.post(it) }
                device.createCaptureSession(SessionConfiguration(SessionConfiguration.SESSION_REGULAR, outputs, executor, callback))
            } else {
                @Suppress("DEPRECATION")
                device.createCaptureSession(surfaces, callback, handler)
            }
        } catch (e: Exception) {
            lost(state, codeOf(e))
        }
    }

    /** Prefers 4:3 sizes, matching most sensors. */
    private fun pick(sizes: Array<Size>, choose: (List<Size>) -> Size?): Size =
        choose(sizes.filter { it.width * 3 == it.height * 4 }) ?: choose(sizes.toList()) ?: sizes.first()

    private fun sensorOrientation(state: Open) =
        state.characteristics.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90

    private fun front(state: Open) =
        manager.getCameraCharacteristics(state.id.logical).get(CameraCharacteristics.LENS_FACING) ==
            CameraMetadata.LENS_FACING_FRONT

    /** Writes the plan from Dart into a request. Its values are already in range. */
    private fun write(state: Open, builder: CaptureRequest.Builder, plan: Map<*, *>, preview: Boolean) {
        val shutter = plan[if (preview) "previewShutterNs" else "shutterNs"] as Number?
        val iso = plan[if (preview) "previewIso" else "iso"] as Number?
        if (shutter != null && iso != null) {
            builder.set(CaptureRequest.CONTROL_AE_MODE, CameraMetadata.CONTROL_AE_MODE_OFF)
            builder.set(CaptureRequest.SENSOR_EXPOSURE_TIME, shutter.toLong())
            builder.set(CaptureRequest.SENSOR_SENSITIVITY, iso.toInt())
            (plan[if (preview) "previewFrameNs" else "frameNs"] as Number?)?.let {
                builder.set(CaptureRequest.SENSOR_FRAME_DURATION, it.toLong())
            }
        } else {
            (plan["evIndex"] as Number?)?.let { builder.set(CaptureRequest.CONTROL_AE_EXPOSURE_COMPENSATION, it.toInt()) }
        }
        val focus = plan["focus"] as Number?
        val modes = state.characteristics.get(CameraCharacteristics.CONTROL_AF_AVAILABLE_MODES) ?: IntArray(0)
        if (focus != null) {
            builder.set(CaptureRequest.CONTROL_AF_MODE, CameraMetadata.CONTROL_AF_MODE_OFF)
            builder.set(CaptureRequest.LENS_FOCUS_DISTANCE, focus.toFloat())
        } else if (CameraMetadata.CONTROL_AF_MODE_CONTINUOUS_PICTURE in modes) {
            builder.set(CaptureRequest.CONTROL_AF_MODE, CameraMetadata.CONTROL_AF_MODE_CONTINUOUS_PICTURE)
        }
        val gains = plan["wbGains"] as List<*>?
        val transform = state.transform
        state.awaitingTransform = gains != null && transform == null
        if (gains != null && transform != null) {
            val (r, g, b) = gains.map { (it as Number).toFloat() }
            builder.set(CaptureRequest.CONTROL_AWB_MODE, CameraMetadata.CONTROL_AWB_MODE_OFF)
            builder.set(CaptureRequest.COLOR_CORRECTION_MODE, CameraMetadata.COLOR_CORRECTION_MODE_TRANSFORM_MATRIX)
            builder.set(CaptureRequest.COLOR_CORRECTION_TRANSFORM, transform)
            builder.set(CaptureRequest.COLOR_CORRECTION_GAINS, RggbChannelVector(r, g, g, b))
        }
    }

    private fun applyPreview() {
        val state = current ?: return
        val session = state.session ?: return
        try {
            val builder = session.device.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW)
            builder.addTarget(state.preview!!)
            builder.addTarget(state.analysis!!.surface)
            write(state, builder, state.plan, true)
            session.setRepeatingRequest(builder.build(), object : CameraCaptureSession.CaptureCallback() {
                override fun onCaptureCompleted(s: CameraCaptureSession, request: CaptureRequest, result: TotalCaptureResult) {
                    onMetadata(state, request, result)
                }
            }, handler)
        } catch (e: Exception) {
            emit(mapOf("type" to "error", "code" to codeOf(e)))
        }
    }

    private fun onMetadata(state: Open, request: CaptureRequest, result: TotalCaptureResult) {
        if (current !== state) return
        if (request.get(CaptureRequest.CONTROL_AWB_MODE) != CameraMetadata.CONTROL_AWB_MODE_OFF) {
            result.get(CaptureResult.COLOR_CORRECTION_TRANSFORM)?.let { state.transform = it }
            if (state.awaitingTransform && state.transform != null) applyPreview()
        }
        val now = SystemClock.elapsedRealtime()
        if (now - state.lastMeter < 500) return
        state.lastMeter = now
        val autoExposure = request.get(CaptureRequest.CONTROL_AE_MODE) != CameraMetadata.CONTROL_AE_MODE_OFF
        val autoFocus = request.get(CaptureRequest.CONTROL_AF_MODE) != CameraMetadata.CONTROL_AF_MODE_OFF
        emit(mapOf(
            "type" to "meter",
            "shutterNs" to if (autoExposure) result.get(CaptureResult.SENSOR_EXPOSURE_TIME) else null,
            "iso" to if (autoExposure) result.get(CaptureResult.SENSOR_SENSITIVITY) else null,
            "focus" to if (autoFocus) result.get(CaptureResult.LENS_FOCUS_DISTANCE)?.toDouble() else null,
        ))
    }

    /** Sends a small brightness image for the histogram and focus peaking. */
    private fun onFrame(state: Open, reader: ImageReader) {
        val image = reader.acquireLatestImage() ?: return
        image.use {
            val now = SystemClock.elapsedRealtime()
            if (current !== state || now - state.lastFrame < 120) return
            state.lastFrame = now
            val plane = it.planes[0]
            val step = maxOf(1, it.width / 160)
            val width = it.width / step
            val height = it.height / step
            val bytes = ByteArray(width * height)
            val buffer = plane.buffer
            for (y in 0 until height) {
                for (x in 0 until width) {
                    bytes[y * width + x] = buffer.get(y * step * plane.rowStride + x * step * plane.pixelStride)
                }
            }
            emit(mapOf(
                "type" to "frame",
                "bytes" to bytes,
                "width" to width,
                "height" to height,
                "rotation" to sensorOrientation(state),
                "mirrored" to front(state),
            ))
        }
    }

    private fun capture(plan: Map<*, *>, result: MethodChannel.Result) {
        val state = current
        val session = state?.session
        if (state == null || session == null) return fail(result, "camera")
        if (state.shot != null) return fail(result, "busy")
        try {
            val builder = session.device.createCaptureRequest(CameraDevice.TEMPLATE_STILL_CAPTURE)
            builder.addTarget(state.still!!.surface)
            write(state, builder, plan, false)
            val shot = Shot(result)
            val tilt = if (front(state)) -deviceRotation else deviceRotation
            shot.orientation = (sensorOrientation(state) + tilt + 360) % 360
            if (!state.raw) {
                builder.set(CaptureRequest.JPEG_ORIENTATION, shot.orientation)
                builder.set(CaptureRequest.JPEG_QUALITY, 95.toByte())
            }
            state.shot = shot
            session.capture(builder.build(), object : CameraCaptureSession.CaptureCallback() {
                @Suppress("DEPRECATION")
                override fun onCaptureCompleted(s: CameraCaptureSession, request: CaptureRequest, total: TotalCaptureResult) {
                    val physical = state.id.physical
                    shot.metadata = if (physical != null && Build.VERSION.SDK_INT >= 28) {
                        total.physicalCameraResults[physical] ?: total
                    } else {
                        total
                    }
                    finishShot(state)
                }

                override fun onCaptureFailed(s: CameraCaptureSession, request: CaptureRequest, failure: CaptureFailure) {
                    if (state.shot !== shot) return
                    state.shot = null
                    shot.image?.close()
                    fail(shot.result, "camera")
                }
            }, handler)
        } catch (e: Exception) {
            state.shot = null
            fail(result, codeOf(e), e.message)
        }
    }

    /** Saves once both the pixels and the metadata have arrived. */
    private fun finishShot(state: Open) {
        val shot = state.shot ?: return
        val image = shot.image ?: return
        val metadata = shot.metadata ?: return
        state.shot = null
        try {
            if (state.raw) {
                // DngCreator reads the image directly, so this stays on the camera thread.
                val name = image.use {
                    PhotoStore.save(activity, true) { out ->
                        DngCreator(state.characteristics, metadata).use { dng ->
                            dng.setOrientation(exifOrientation(shot.orientation))
                            dng.writeImage(out, it)
                        }
                    }
                }
                reply(shot.result, name)
            } else {
                val bytes = image.use { val b = it.planes[0].buffer; ByteArray(b.remaining()).also(b::get) }
                io.execute {
                    try {
                        reply(shot.result, PhotoStore.save(activity, false) { it.write(bytes) })
                    } catch (e: Exception) {
                        fail(shot.result, "save_failed", e.message)
                    }
                }
            }
        } catch (e: Exception) {
            fail(shot.result, "save_failed", e.message)
        }
    }

    private fun exifOrientation(degrees: Int) = when (degrees) {
        90 -> ExifInterface.ORIENTATION_ROTATE_90
        180 -> ExifInterface.ORIENTATION_ROTATE_180
        270 -> ExifInterface.ORIENTATION_ROTATE_270
        else -> ExifInterface.ORIENTATION_NORMAL
    }

    private fun close() {
        val state = current ?: return
        current = null
        state.opening?.let { fail(it, "camera") }
        state.shot?.let {
            it.image?.close()
            fail(it.result, "camera")
        }
        state.shot = null
        try {
            state.session?.close()
        } catch (_: Exception) {
        }
        state.device?.close()
        state.analysis?.close()
        state.still?.close()
        state.preview?.release()
        state.texture?.let { main.post { it.release() } }
    }

    private fun startSensors() {
        stopSensors()
        orientation.enable()
        sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)?.let {
            sensors.registerListener(this, it, SensorManager.SENSOR_DELAY_UI)
        }
    }

    private fun stopSensors() {
        orientation.disable()
        sensors.unregisterListener(this)
    }

    override fun onSensorChanged(event: SensorEvent) {
        val now = SystemClock.elapsedRealtime()
        if (now - lastLevel < 100) return
        lastLevel = now
        emit(mapOf("type" to "level", "x" to event.values[0].toDouble(), "y" to event.values[1].toDouble()))
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    fun dispose() {
        stopSensors()
        events = null
        handler.post {
            close()
            thread.quitSafely()
        }
        io.shutdown()
    }

    private companion object {
        const val PERMISSION_REQUEST = 4101
    }
}
