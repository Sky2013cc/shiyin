import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiyin/ui/glass_nav_bar.dart';
import 'package:shiyin/ui/theme.dart';

void main() {
  test('seed colors map to their own hue family', () {
    final blue = ShiyinTheme.seedScheme(const Color(0xFF4F6BFF), Brightness.light);
    final purple = ShiyinTheme.seedScheme(const Color(0xFF6C5CE7), Brightness.light);
    final green = ShiyinTheme.seedScheme(const Color(0xFF43D6A0), Brightness.light);
    expect(blue.primary, isNot(purple.primary));
    expect(blue.primary, isNot(green.primary));
    // 蓝色种子的主色应当偏蓝（B 通道 > R 通道），不能再是薄荷绿
    expect(blue.primary.b, greaterThan(blue.primary.r));
  });

  testWidgets('nav drag reports finger position and settles', (tester) async {
    final position = ValueNotifier<double>(0);
    final dragged = <double>[];
    int? changed;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 320,
            child: GlassNavBar(
              index: 0,
              onChanged: (i) => changed = i,
              items: const [
                GlassNavItem(Icons.explore, Icons.explore, '发现'),
                GlassNavItem(Icons.search, Icons.search, '搜索'),
                GlassNavItem(Icons.library_music, Icons.library_music, '我的'),
              ],
              position: position,
              onDrag: dragged.add,
            ),
          ),
        ),
      ),
    ));
    await tester.drag(find.byType(GlassNavBar), const Offset(110, 0));
    await tester.pumpAndSettle();
    expect(dragged, isNotEmpty);
    expect(dragged.last, greaterThan(0.2));
    expect(changed, 1);
  });
}
