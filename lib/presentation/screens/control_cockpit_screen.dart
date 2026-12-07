import 'package:material_ui/material_ui.dart';

import '../widgets/landscape_cockpit_layout.dart';
import '../widgets/portrait_cockpit_layout.dart';

class ControlCockpitScreen extends StatelessWidget {
  const ControlCockpitScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isLandscape =
                constraints.maxWidth > constraints.maxHeight &&
                constraints.maxWidth >= 520;

            return isLandscape
                ? const LandscapeCockpitLayout()
                : const PortraitCockpitLayout();
          },
        ),
      ),
    );
  }
}
