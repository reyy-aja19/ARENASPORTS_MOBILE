import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';
import '../widgets/point_center.dart';

class PointScreen extends StatelessWidget {
  const PointScreen({super.key, this.refreshSignal});

  final Listenable? refreshSignal;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: const ArenaAppBar(
        automaticallyImplyLeading: false,
        title: 'Poin & Voucher',
      ),
      body: SafeArea(
        child: PointCenter(refreshSignal: refreshSignal),
      ),
    );
  }
}
