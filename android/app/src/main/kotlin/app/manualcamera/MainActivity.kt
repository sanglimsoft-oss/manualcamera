package app.manualcamera

import android.view.KeyEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var camera: CameraBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        camera = CameraBridge(this, flutterEngine.renderer, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        val volume = keyCode == KeyEvent.KEYCODE_VOLUME_UP || keyCode == KeyEvent.KEYCODE_VOLUME_DOWN
        val bridge = camera
        if (volume && bridge != null && bridge.volumeShutter) {
            if (event?.repeatCount == 0) bridge.onVolumeKey()
            return true
        }
        return super.onKeyDown(keyCode, event)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        camera?.onPermissionResult(requestCode)
    }

    override fun onDestroy() {
        camera?.dispose()
        camera = null
        super.onDestroy()
    }
}
