import 'package:flutter/material.dart';
import '/views/views.dart';

/// True when [context] sits on a full page route (a pushed page, or a page
/// hosted inside the desktop shell) and not on a dialog / side sheet / bottom
/// sheet. Detail pages use it to decide whether to show a Back button.
bool isFullPageRoute(BuildContext context) =>
    ModalRoute.of(context) is PageRoute && Navigator.canPop(context);

class Back extends StatelessWidget {
  final bool pop;
  final Color? color;
  const Back({super.key, this.pop = false, this.color});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: "Back",
      icon: Icon(
        Icons.arrow_back_ios_new_rounded,
        color: color ?? Theme.of(context).colorScheme.onSurface,
      ),
      onPressed: () async {
        if (pop) {
          var result = await showDialog(
            context: context,
            barrierDismissible: false,
            builder: (context) {
              return ConfirmDialog(
                title: 'Exit',
                content: 'Are you sure want to exit?',
              );
            },
          );
          if (result != null && result) {
            if (Navigator.canPop(context)) {
              Navigator.pop(context);
            }
          }
        } else {
          if (Navigator.canPop(context)) {
            Navigator.pop(context);
          }
        }
      },
    );
  }
}