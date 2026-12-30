import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'theme.dart';
import 'widgets.dart';

// Alt sayfa, onay ve kısa bildirim. Uygulamada Material'in AlertDialog'u ve düz SnackBar'ı kullanılmaz.

/// Alt sayfa açar: ekranın kenarlarından 8px içeride yüzen beyaz kart. İçeriği [SheetFrame] çizer.
/// [locked]: dışına dokununca ve aşağı çekince kapanmaz (iş sürüyor).
Future<Out?> showBSheet<Out>(
  BuildContext context,
  WidgetBuilder builder, {
  bool locked = false,
}) => showModalBottomSheet<Out>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  isDismissible: !locked,
  enableDrag: !locked,
  elevation: 0,
  backgroundColor: Colors.transparent,
  barrierColor: const Color(0x730F1729),
  barrierLabel: 'Kapat',
  builder: builder,
);

/// Alt sayfanın tek yapısı: tutamak, başlık satırı, kayan gövde, altta kaymayan düğmeler.
/// Yükseklik içerikten gelir; ekranı aşarsa gövde kayar, düğmeler hep görünür. Klavye açılınca sayfa yükselir.
class SheetFrame extends StatelessWidget {
  const SheetFrame({
    super.key,
    this.title,
    this.text,
    required this.child,
    this.actions = const [],
    this.close = false,
    this.handle = true,
    this.fill = false,
    this.leading,
    this.gap = 16,
    this.live = false,
  });
  final String? title;
  final String? text;

  /// Başlığın solunda (avatar, cihaz çizimi).
  final Widget? leading;
  final Widget child;

  /// Altta, üstten alta tam genişlik düğmeler.
  final List<Widget> actions;

  /// Sağ üstte kapatma düğmesi.
  final bool close;
  final bool handle;

  /// true: içerik kısa olsa da ekran boyunca uzar ("Burda!" anı).
  final bool fill;
  final double gap;

  /// Başlık değişince ekran okuyucu kendiliğinden okur (süren iş).
  final bool live;

  @override
  Widget build(BuildContext context) {
    final m = MediaQuery.of(context);
    final keyboard = m.viewInsets.bottom;
    final safe = keyboard > 0 ? 0.0 : m.viewPadding.bottom;
    final head = title != null || leading != null || close;
    // Tutamaksız ve başlıksız sayfada içerik üst kenara kadar çizilir.
    final bare = !handle && !head && text == null;
    final top = bare
        ? 24.0
        : head || text != null
        ? 6.0
        : 0.0;
    final double bottom = actions.isEmpty ? 14 + math.max(8.0, safe) : 16.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(8, 8, 8, 8 + keyboard),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(38),
        ),
        child: Column(
          mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: bare ? 0 : 24,
              child: handle
                  ? Center(
                      child: Container(
                        width: 42,
                        height: 5,
                        decoration: BoxDecoration(
                          color: C.line2,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    )
                  : null,
            ),
            if (head)
              Padding(
                padding: EdgeInsets.fromLTRB(22, 4, close ? 14 : 22, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (leading != null) ...[
                      leading!,
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(top: close ? 8 : 0),
                        child: title == null
                            ? null
                            : Semantics(
                                header: true,
                                liveRegion: live,
                                child: Text(title!, style: T.h2),
                              ),
                      ),
                    ),
                    if (close)
                      RoundButton(
                        'x',
                        label: 'Kapat',
                        flat: true,
                        onTap: () => Navigator.maybePop(context),
                      ),
                  ],
                ),
              ),
            Flexible(
              fit: fill ? FlexFit.tight : FlexFit.loose,
              child: LayoutBuilder(
                builder: (_, c) => _Fades(
                  // Başlıksız ve tutamaksız sayfada içerik zaten sayfanın kendi kenarında biter.
                  top: !bare,
                  bottom: bottom,
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.fromLTRB(22, top, 22, bottom),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: fill
                            ? math.max(0, c.maxHeight - top - bottom)
                            : 0,
                      ),
                      // Başlıksız uzun sayfada içerik boşluğu kendisi dağıtır.
                      child: fill && !head && text == null
                          ? child
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (text != null)
                                  Padding(
                                    padding: EdgeInsets.only(bottom: gap),
                                    child: Text(
                                      text!,
                                      style: T.body.on(C.muted),
                                    ),
                                  )
                                else if (head)
                                  SizedBox(height: gap - 6),
                                child,
                              ],
                            ),
                    ),
                  ),
                ),
              ),
            ),
            if (actions.isNotEmpty)
              Padding(
                padding: EdgeInsets.fromLTRB(22, 0, 22, math.max(18, safe)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, a) in actions.indexed) ...[
                      if (i > 0) const SizedBox(height: 8),
                      a,
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Kayan gövdenin kenar geçişleri: içerik başlığın altında ve sayfanın sonunda yarım satırla kesilmesin.
/// Üstteki geçiş kaydıkça büyür; kaymamış gövdenin ilk satırını soldurmaz.
class _Fades extends StatefulWidget {
  const _Fades({required this.top, required this.bottom, required this.child});
  final bool top;

  /// Gövdenin alt boşluğu kadar: sonuna kadar kayınca son satır geçişin üstünde kalır.
  final double bottom;
  final Widget child;
  @override
  State<_Fades> createState() => _FadesState();
}

class _FadesState extends State<_Fades> {
  double _top = 0;

  /// İçerideki alanların kendi kayması sayılmaz (depth). Klavye kapanınca gövde kaydırılmadan da yerine döner; onu
  /// yalnızca ölçü bildirimi söyler.
  bool _moved(Notification n) {
    final m = switch (n) {
      ScrollNotification(depth: 0) => n.metrics,
      ScrollMetricsNotification(depth: 0) => n.metrics,
      _ => null,
    };
    final top = m?.pixels.clamp(0.0, 14.0);
    if (top != null && top != _top) setState(() => _top = top);
    return false;
  }

  @override
  Widget build(BuildContext context) => NotificationListener<Notification>(
    onNotification: _moved,
    child: Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        if (widget.top) EdgeFade(height: _top, color: Colors.white, solid: 0),
        EdgeFade(
          height: widget.bottom,
          color: Colors.white,
          up: true,
          solid: 0,
        ),
      ],
    ),
  );
}

/// Onay sorusu. true: kullanıcı [action]'a bastı. [danger]: geri dönüşü zor iş, kırmızı düğme.
Future<bool> confirmSheet(
  BuildContext context, {
  required String title,
  required String text,
  required String action,
  String cancel = 'Vazgeç',
  bool danger = false,
}) async =>
    await showBSheet<bool>(
      context,
      (c) => SheetFrame(
        title: title,
        text: text,
        gap: 4,
        actions: [
          BButton(
            action,
            kind: danger ? BKind.danger : BKind.blue,
            onPressed: () => Navigator.pop(c, true),
          ),
          BButton(
            cancel,
            kind: BKind.ghost,
            onPressed: () => Navigator.pop(c, false),
          ),
        ],
        child: const SizedBox.shrink(),
      ),
    ) ??
    false;

enum ToastKind { ok, bad, info }

/// Kısa bildirim: altta yüzen beyaz hap; gezinme varsa Scaffold onu üstüne oturtur (home.dart). Ekran okuyucuya
/// kendiliğinden okunur. [action]: "Geri al" gibi tek eylem.
void toast(
  BuildContext context,
  String text, {
  ToastKind kind = ToastKind.info,
  String? action,
  VoidCallback? onAction,
  Duration? duration,
  String? icon,
}) {
  final m = ScaffoldMessenger.maybeOf(context);
  if (m == null) return;
  if (kind == ToastKind.bad) Feel.fail();
  final (bg, fg, mark) = switch (kind) {
    ToastKind.ok => (C.ok, C.ink, 'check'),
    ToastKind.bad => (C.badS, C.bad, 'alert'),
    ToastKind.info => (C.soft, C.ink2, 'bell'),
  };
  m
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        // Uzun cümle okunana kadar durur.
        duration:
            duration ??
            Duration(milliseconds: (text.length * 65).clamp(2800, 8000)),
        elevation: 0,
        backgroundColor: Colors.transparent,
        behavior: SnackBarBehavior.floating,
        clipBehavior: Clip.none, // yoksa gölge köşelerde kesilir
        padding: EdgeInsets.zero,
        margin: const EdgeInsets.fromLTRB(18, 0, 18, 12),
        content: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(R.row),
            boxShadow: const [
              BoxShadow(color: Color(0x140F1729), blurRadius: 3),
              BoxShadow(
                color: Color(0x4D0F1729),
                blurRadius: 34,
                spreadRadius: -10,
                offset: Offset(0, 14),
              ),
            ],
          ),
          child: Row(
            children: [
              IconDisc(icon ?? mark, size: 30, bg: bg, fg: fg, icon: 16),
              const SizedBox(width: 12),
              Expanded(
                child: Text(text, style: t(14, w: FontWeight.w700, h: 1.35)),
              ),
              if (action != null)
                Tappable(
                  hit: true,
                  radius: R.pill,
                  onTap: () {
                    m.hideCurrentSnackBar();
                    onAction?.call();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      action,
                      style: t(14, w: FontWeight.w800, c: C.brandD),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
}
