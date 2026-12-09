import 'package:flutter/widgets.dart';

/// Membungkus halaman agar state-nya tetap hidup saat dipakai di [PageView].
///
/// Ini mencegah halaman me-reload / mereset posisi scroll ketika user
/// berpindah tab lewat swipe maupun tap BottomNavigationBar.
class KeepAlivePage extends StatefulWidget {
  const KeepAlivePage({super.key, required this.child});

  final Widget child;

  @override
  State<KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<KeepAlivePage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
