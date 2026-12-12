import 'package:flutter/material.dart';

import '../session.dart';
import '../staff/courses.dart';
import '../student/courses.dart';
import '../student/progress.dart';
import '../staff/today.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'profile.dart';
import 'student_today.dart';

// Ana kabuk: rolün sekmeleri ve yüzen gezinme hapı (66px mürekkep hap; etkin öğe mavi hap ve etiket).
// Öğrenci: Bugün, Dersler, Devamım, Profil. Öğretmen ya da yönetici: Bugün (canlı yoklama, Cihaza yükle), Dersler, Profil.

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final staff = Session.instance.staff;
    final tabs = <(String, String, Widget)>[
      ('home', 'Bugün', staff ? const StaffToday() : const StudentToday()),
      if (staff) ('book', 'Dersler', const CoursesScreen()),
      if (!staff) ('cal', 'Dersler', const MyCoursesScreen()),
      if (!staff) ('chart', 'Devamım', const ProgressScreen()),
      ('user', 'Profil', const ProfileScreen()),
    ];
    final i = _tab.clamp(0, tabs.length - 1);
    return Scaffold(
      body: Stack(
        children: [
          AppScreen(
            padding: EdgeInsets.zero,
            child: IndexedStack(
              index: i,
              children: [for (final t in tabs) t.$3],
            ),
          ),
          Positioned(
            left: 18,
            right: 18,
            bottom: 18 + MediaQuery.of(context).padding.bottom * .5,
            child: Container(
              height: 66,
              padding: const EdgeInsets.symmetric(horizontal: 9),
              decoration: BoxDecoration(
                color: C.ink,
                borderRadius: BorderRadius.circular(999),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x990F1729),
                    blurRadius: 30,
                    spreadRadius: -14,
                    offset: Offset(0, 16),
                  ),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final (k, tab) in tabs.indexed)
                    Semantics(
                      button: true,
                      selected: k == i,
                      label: tab.$2,
                      child: GestureDetector(
                        onTap: () => setState(() => _tab = k),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 300),
                          curve: Curves.easeOutExpo,
                          height: 48,
                          padding: EdgeInsets.symmetric(
                            horizontal: k == i ? 18 : 12,
                          ),
                          decoration: BoxDecoration(
                            color: k == i ? C.brand : Colors.transparent,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              BIcon(
                                tab.$1,
                                color: k == i
                                    ? Colors.white
                                    : const Color(0xFFAEB9CB),
                              ),
                              if (k == i) ...[
                                const SizedBox(width: 8),
                                Text(
                                  tab.$2,
                                  style: t(
                                    14.5,
                                    w: FontWeight.w700,
                                    c: Colors.white,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
