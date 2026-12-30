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

typedef _Tab = ({String icon, String label, Widget child});

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  final _scroll = List.generate(4, (_) => ScrollController());

  @override
  void dispose() {
    for (final c in _scroll) {
      c.dispose();
    }
    super.dispose();
  }

  /// Etkin sekmeye yeniden dokununca liste başa döner.
  void _go(int k) {
    if (k != _tab) return setState(() => _tab = k);
    final c = _scroll[k];
    if (c.hasClients) {
      c.animateTo(
        0,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final staff = Session.instance.staff;
    final tabs = <_Tab>[
      (
        icon: 'home',
        label: 'Bugün',
        child: staff ? const StaffToday() : const StudentToday(),
      ),
      if (staff) (icon: 'book', label: 'Dersler', child: const CoursesScreen()),
      if (!staff)
        (icon: 'cal', label: 'Dersler', child: const MyCoursesScreen()),
      if (!staff)
        (icon: 'chart', label: 'Devamım', child: const ProgressScreen()),
      (icon: 'user', label: 'Profil', child: const ProfileScreen()),
    ];
    final i = _tab.clamp(0, tabs.length - 1);
    final safe = MediaQuery.viewPaddingOf(context).bottom;
    return PopScope(
      canPop: i == 0, // Android geri tuşu önce Bugün'e döner
      onPopInvokedWithResult: (did, _) {
        if (!did) setState(() => _tab = 0);
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        resizeToAvoidBottomInset: false,
        // Bu yuvada durunca kısa bildirim, hangi ekrandan gelirse gelsin hapın üstüne oturur.
        floatingActionButtonLocation: const _PillSpot(),
        floatingActionButton: SizedBox(
          width: MediaQuery.sizeOf(context).width - 36,
          child: _NavPill(tabs: tabs, index: i, onTap: _go),
        ),
        body: DecoratedBox(
          decoration: const BoxDecoration(gradient: screenGradient),
          child: Stack(
            children: [
              Positioned.fill(
                child: UnderNav(
                  child: IndexedStack(
                    index: i,
                    children: [
                      for (final (k, tab) in tabs.indexed)
                        AnimatedOpacity(
                          opacity: k == i ? 1 : 0,
                          duration: dur(context, k == i ? 200 : 0),
                          child: AnimatedSlide(
                            offset: k == i ? Offset.zero : const Offset(0, .01),
                            duration: dur(context, k == i ? 260 : 0),
                            curve: Curves.easeOutCubic,
                            child: PrimaryScrollController(
                              controller: _scroll[k],
                              child: tab.child,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              EdgeFade(
                height: 80 + safe * .5, // hapın üst kenarı
                color: Colors.white,
                up: true,
                solid: .3,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Hapın yeri: kenarlardan 18px, altta güvenli alanın yarısı kadar yukarıda.
class _PillSpot extends FloatingActionButtonLocation {
  const _PillSpot();
  @override
  Offset getOffset(ScaffoldPrelayoutGeometry g) => Offset(
    18,
    g.scaffoldSize.height -
        g.floatingActionButtonSize.height -
        14 -
        g.minViewPadding.bottom * .5,
  );
}

/// Yüzen gezinme: 66px mürekkep hap, altta kayan tek mavi gösterge. İkonların yeri sabit aralıklıdır; her hücrenin
/// tamamı dokunulur.
class _NavPill extends StatelessWidget {
  const _NavPill({
    required this.tabs,
    required this.index,
    required this.onTap,
  });
  final List<_Tab> tabs;
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.25,
    child: Container(
      height: 66,
      decoration: BoxDecoration(
        color: C.ink,
        borderRadius: BorderRadius.circular(R.pill),
        border: Border.all(color: const Color(0x24FFFFFF)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x990F1729),
            blurRadius: 30,
            spreadRadius: -14,
            offset: Offset(0, 16),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final n = tabs.length;
          final grow = MediaQuery.textScalerOf(context).scale(10) / 10;
          final active = (140 * grow).clamp(0.0, c.maxWidth - (n - 1) * 50);
          final idle = (c.maxWidth - active) / (n - 1);
          final d = dur(context, 320);
          return Stack(
            children: [
              AnimatedPositioned(
                duration: d,
                curve: Curves.easeOutCubic,
                left: index * idle,
                width: active,
                top: 0,
                bottom: 0,
                child: Container(
                  margin: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: C.brand,
                    borderRadius: BorderRadius.circular(R.pill),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final (k, tab) in tabs.indexed)
                    AnimatedContainer(
                      duration: d,
                      curve: Curves.easeOutCubic,
                      width: k == index ? active : idle,
                      height: double.infinity,
                      child: Tappable(
                        label: tab.label,
                        selected: k == index,
                        dim: false,
                        scale: .94,
                        onTap: () => onTap(k),
                        child: Center(child: _item(tab, k == index)),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    ),
  );

  Widget _item(_Tab tab, bool on) => on
      ? Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                BIcon(tab.icon, color: Colors.white, stroke: 2.1),
                const SizedBox(width: 8),
                Text(
                  tab.label,
                  maxLines: 1,
                  style: t(14.5, w: FontWeight.w700, c: Colors.white),
                ),
              ],
            ),
          ),
        )
      : BIcon(tab.icon, size: 22, color: const Color(0xFFAEB9CB));
}
