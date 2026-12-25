package app.noriori

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var backupFolder: BackupFolderChannel? = null
    private var filePick: FilePickChannel? = null
    private var storage: StorageChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        backupFolder = BackupFolderChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        filePick = FilePickChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        storage = StorageChannel(flutterEngine.dartExecutor.binaryMessenger)
    }

    /** 첫 화면(지도 탭)에서 뒤로 가면 활동을 끝내지 않고 뒤로 물린다. 다시 열면 보던 탭과 지도 자리가 그대로다.
     *  뿌리 활동이 아니면 false라 Flutter가 원래대로 끝낸다 */
    override fun popSystemNavigator(): Boolean = moveTaskToBack(false)

    @Deprecated("Flutter의 활동 결과 경로를 그대로 쓴다")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        backupFolder?.onActivityResult(requestCode, resultCode, data)
        filePick?.onActivityResult(requestCode, resultCode, data)
    }
}
