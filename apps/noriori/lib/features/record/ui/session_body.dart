import 'package:flutter/material.dart';

/// 목록 위에 붙박이 줄([chrome])을 둔 화면의 몸통. 역 선택기·운행 계통 입력·기록 나누기가 함께 쓴다.
///
/// 가로로 돌리면 노치 쪽 여백을 비운다. 화면이 낮으면(가로 화면, 화면 나누기) 붙박이 줄이 몸통의 반을 넘지 않게 하고 그 안에서 굴린다.
/// 그러지 않으면 붙박이 줄만으로 몸통을 넘쳐 목록이 사라지고 노란 넘침 표시가 떴다.
class SessionBody extends StatelessWidget {
  const SessionBody({super.key, required this.chrome, required this.list});

  final List<Widget> chrome;
  final Widget list;

  /// 붙박이 줄이 다 보이고도 역 서너 줄이 남는 높이.
  static const _tall = 360.0;

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        bottom: false,
        child: LayoutBuilder(builder: (context, box) {
          final short = box.maxHeight < _tall;
          final column = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: chrome);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 높이가 바뀌어도 자식 차례는 같다. 달라지면 목록이 새로 만들어져 맨 위로 돌아간다
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: short ? box.maxHeight / 2 : double.infinity),
                child: short ? SingleChildScrollView(child: column) : column,
              ),
              Expanded(child: list),
            ],
          );
        }),
      );
}
