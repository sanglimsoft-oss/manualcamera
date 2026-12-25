package app.manualcamera

import android.graphics.ImageFormat
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CameraMetadata
import android.os.Build
import kotlin.math.sqrt

/** A logical camera, or one physical sensor behind it. */
data class LensId(val logical: String, val physical: String?) {
    override fun toString() = if (physical == null) logical else "$logical/$physical"

    companion object {
        fun parse(text: String) = LensId(text.substringBefore('/'), text.substringAfter('/', "").ifEmpty { null })
    }
}

/** Describes lenses for Dart. Keys match LensInfo.fromMap. */
object Lenses {
    fun all(manager: CameraManager): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        for (id in manager.cameraIdList) {
            out.add(describe(manager, LensId(id, null)))
            if (Build.VERSION.SDK_INT >= 28) {
                val physical = manager.getCameraCharacteristics(id).physicalCameraIds
                if (physical.size > 1) {
                    for (p in physical.sorted()) out.add(describe(manager, LensId(id, p)))
                }
            }
        }
        return out
    }

    fun describe(manager: CameraManager, id: LensId): Map<String, Any?> {
        val logical = manager.getCameraCharacteristics(id.logical)
        if (id.physical == null) return read(logical) + ("id" to id.toString())
        return read(manager.getCameraCharacteristics(id.physical)) + mapOf(
            "id" to id.toString(),
            "facing" to facing(logical),
            "parent" to read(logical),
        )
    }

    private fun facing(c: CameraCharacteristics) = when (c.get(CameraCharacteristics.LENS_FACING)) {
        CameraMetadata.LENS_FACING_FRONT -> "front"
        CameraMetadata.LENS_FACING_EXTERNAL -> "external"
        else -> "back"
    }

    private fun read(c: CameraCharacteristics): Map<String, Any?> {
        val caps = c.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES) ?: IntArray(0)
        val manualSensor = CameraMetadata.REQUEST_AVAILABLE_CAPABILITIES_MANUAL_SENSOR in caps &&
            c.get(CameraCharacteristics.CONTROL_AE_AVAILABLE_MODES)?.contains(CameraMetadata.CONTROL_AE_MODE_OFF) == true
        val out = mutableMapOf<String, Any?>("facing" to facing(c))

        val focal = c.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)?.firstOrNull()
        val size = c.get(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE)
        out["focalLength"] = focal?.toDouble()
        out["aperture"] = c.get(CameraCharacteristics.LENS_INFO_AVAILABLE_APERTURES)?.firstOrNull()?.toDouble()
        if (focal != null && size != null) {
            val equivalent = focal * 43.27 / sqrt((size.width * size.width + size.height * size.height).toDouble())
            out["kind"] = if (equivalent < 20) "ultraWide" else if (equivalent > 45) "telephoto" else "wide"
        }
        out["level"] = when (c.get(CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL)) {
            CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_LEGACY -> "LEGACY"
            CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_LIMITED -> "LIMITED"
            CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_FULL -> "FULL"
            CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_3 -> "LEVEL_3"
            CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_EXTERNAL -> "EXTERNAL"
            else -> null
        }
        if (manualSensor) {
            c.get(CameraCharacteristics.SENSOR_INFO_EXPOSURE_TIME_RANGE)?.let { out["shutterNs"] = listOf(it.lower, it.upper) }
            c.get(CameraCharacteristics.SENSOR_INFO_SENSITIVITY_RANGE)?.let { out["iso"] = listOf(it.lower, it.upper) }
            out["maxFrameDurationNs"] = c.get(CameraCharacteristics.SENSOR_INFO_MAX_FRAME_DURATION)
        }
        val nearest = c.get(CameraCharacteristics.LENS_INFO_MINIMUM_FOCUS_DISTANCE) ?: 0f
        val afOff = c.get(CameraCharacteristics.CONTROL_AF_AVAILABLE_MODES)?.contains(CameraMetadata.CONTROL_AF_MODE_OFF) == true
        if (nearest > 0f && afOff) out["focus"] = listOf(0.0, nearest.toDouble())

        val ev = c.get(CameraCharacteristics.CONTROL_AE_COMPENSATION_RANGE)
        val step = c.get(CameraCharacteristics.CONTROL_AE_COMPENSATION_STEP)?.toDouble() ?: 0.0
        if (ev != null && step > 0 && ev.lower < ev.upper) {
            out["ev"] = listOf(ev.lower * step, ev.upper * step)
            out["evStep"] = step
        }

        val awbOff = c.get(CameraCharacteristics.CONTROL_AWB_AVAILABLE_MODES)?.contains(CameraMetadata.CONTROL_AWB_MODE_OFF) == true
        val matrix1 = c.get(CameraCharacteristics.SENSOR_COLOR_TRANSFORM1)
        if (awbOff && matrix1 != null && CameraMetadata.REQUEST_AVAILABLE_CAPABILITIES_MANUAL_POST_PROCESSING in caps) {
            out["manualWb"] = true
            // Camera2 reports no upper gain limit; 3 is a conservative cap.
            out["maxWbGain"] = 3.0
            out["colorMatrix1"] = List(9) { matrix1.getElement(it % 3, it / 3).toDouble() }
            out["kelvin1"] = kelvinOf(c.get(CameraCharacteristics.SENSOR_REFERENCE_ILLUMINANT1))
            c.get(CameraCharacteristics.SENSOR_COLOR_TRANSFORM2)?.let { m ->
                out["colorMatrix2"] = List(9) { m.getElement(it % 3, it / 3).toDouble() }
                out["kelvin2"] = kelvinOf(c.get(CameraCharacteristics.SENSOR_REFERENCE_ILLUMINANT2)?.toInt())
            }
        }
        out["raw"] = CameraMetadata.REQUEST_AVAILABLE_CAPABILITIES_RAW in caps &&
            !c.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)?.getOutputSizes(ImageFormat.RAW_SENSOR).isNullOrEmpty()
        return out
    }

    /** Colour temperature of an EXIF light source code. */
    private fun kelvinOf(illuminant: Int?): Int? = when (illuminant) {
        1, 20 -> 5500
        2 -> 4200
        3, 24 -> 3200
        10, 21 -> 6504
        17 -> 2856
        22 -> 7504
        23 -> 5003
        else -> null
    }
}
