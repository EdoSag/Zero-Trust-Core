import 'package:flutter/material.dart';
import 'package:zt_keyboard_pick/zt_keyboard_pick.dart';

void main() => runApp(const MaterialApp(home: PickCheck()));

/// Shows the page for a pick, as an app does once it is unlocked.
class PickCheck extends StatefulWidget {
  const PickCheck({super.key});

  @override
  State<PickCheck> createState() => _PickCheckState();
}

class _PickCheckState extends State<PickCheck> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ztTakeKeyboardPick(
        context,
        (request) => ZtPickPage(
          title: 'Insert into ZT Keyboard',
          wantsItem: request.wantsItem,
          sections: (_) => [
            ZtPickSection(entries: [ZtPickEntry.value('Hello')]),
          ],
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: Text('Opened the usual way')));
}
