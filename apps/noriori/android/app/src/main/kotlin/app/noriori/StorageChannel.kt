package app.noriori

import android.os.StatFs
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/// 데이터 팩을 받기 전에 남은 공간을 본다 (ARCHITECTURE §4.5).
class StorageChannel(messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    init {
        MethodChannel(messenger, "app.noriori/storage").setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "freeBytes") return result.notImplemented()
        val path = call.argument<String>("path") ?: return result.error("storage", "path 없음", null)
        try {
            result.success(StatFs(path).availableBytes)
        } catch (error: IllegalArgumentException) {
            result.error("storage", error.message, null)
        }
    }
}
