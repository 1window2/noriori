import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../platform/channel_backup_folder.dart';

/// 백업 폴더 줄. 폴더 이름은 길이가 정해지지 않으므로 화면 폭의 45%까지 두 줄로 적고 끝을 말줄임한다.
/// 폭을 정하지 않으면 긴 이름이 줄을 다 차지해 제목이 설 자리가 없다.
class BackupFolderTile extends StatelessWidget {
  const BackupFolderTile({super.key, required this.folder, required this.onTap, this.subtitle});

  final FolderStatus? folder;
  final VoidCallback? onTap;
  final Widget? subtitle;

  @override
  Widget build(BuildContext context) {
    final t = context.t.data;
    return ListTile(
      title: Text(t.folder),
      subtitle: subtitle,
      trailing: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .45),
        child: Text(folder?.name ?? t.folderNone, textAlign: TextAlign.end, maxLines: 2, overflow: TextOverflow.ellipsis),
      ),
      onTap: onTap,
    );
  }
}
