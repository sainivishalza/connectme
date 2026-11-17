import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/states.dart';

/// Shown for an address the app has no page for (an old or mistyped link),
/// instead of the router's own error text.
class NotFoundScreen extends StatelessWidget {
  const NotFoundScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: EmptyState(
            icon: Icons.explore_off_outlined,
            title: "That page isn't here",
            message: 'The link may be old or mistyped.',
            action: AppButton(key: const Key('not_found_home'), label: 'Go to the app', icon: Icons.home_outlined, onPressed: () => context.go('/')),
          ),
        ),
      );
}
