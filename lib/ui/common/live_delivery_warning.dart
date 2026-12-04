import 'package:material_ui/material_ui.dart';

class LiveDeliveryWarning extends StatelessWidget {
  const LiveDeliveryWarning({super.key});

  @override
  Widget build(BuildContext context) => Positioned(
    left: 12,
    right: 12,
    bottom: 60,
    child: IgnorePointer(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Semantics(
          liveRegion: true,
          child: ColoredBox(
            color: Colors.black87,
            child: Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'Stream data is arriving too slowly. Try a lower quality.',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
