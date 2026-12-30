import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter/material.dart';

import '../staff/data.dart' show Doc, ms;
import '../staff/parts.dart' show lessonCode;
import '../ui/reasons.dart';
import '../ui/sheet.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'data.dart';

// Öğretmene bildir (design/index.html 6a2): Bugün, Bağlanamadı ve Ders detayı ekranlarından açılır. Ders başına bir
// istek gönderilir (ikincisini kurallar reddeder); gönderilmişse form yerine onun durumu görünür.
// burda mazeret belgesi almaz; o seçenek öğrenciyi bölümüne yönlendirir.

class RequestScreen extends StatefulWidget {
  const RequestScreen({
    super.key,
    required this.event,
    this.initial = 'cannot-connect',
  });
  final Doc event;
  final String initial;
  @override
  State<RequestScreen> createState() => _RequestScreenState();
}

class _RequestScreenState extends State<RequestScreen> {
  late String _reason = widget.initial;
  final _note = TextEditingController();
  bool _busy = false;
  String? _error;
  StreamSubscription? _sub;

  /// Bu derse gönderilmiş istek; öğretmen sonuçlandırınca ekran açıkken de değişir.
  MyRequest? _sent;

  String get _id => widget.event['id'] as String;

  @override
  void initState() {
    super.initState();
    _sub = watchMyRequest(_id).listen((r) {
      if (mounted) setState(() => _sent = r);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _sub?.cancel();
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    // Ekran kapandıktan sonra da (geç gelen ret) bildirim gösterilebilsin.
    final nav = Navigator.of(context);
    void say(String text, ToastKind kind, [String? icon]) {
      if (!nav.mounted) return;
      toast(nav.context, text, kind: kind, icon: icon);
    }

    try {
      final sent = await sendRequest(
        _id,
        _reason,
        _note.text,
        onLate: (e) => say(_failText(e), ToastKind.bad),
      );
      if (!mounted) return;
      nav.pop();
      sent
          ? say('Öğretmenine gönderildi', ToastKind.ok)
          : say('İnternet gelince gönderilecek', ToastKind.info, 'cloudoff');
    } catch (e) {
      if (!mounted) return;
      Feel.fail();
      setState(() {
        _busy = false;
        _error = _failText(e);
      });
    }
  }

  /// Kurallar yazmayı yalnızca bu derse istek zaten varken reddeder.
  static String _failText(Object e) =>
      e is FirebaseException && e.code == 'permission-denied'
      ? 'Gönderilemedi. Bu derse daha önce istek göndermiş olabilirsin.'
      : 'Gönderilemedi. ${errorText(e)}';

  @override
  Widget build(BuildContext context) {
    // Gönderirken telefondaki kopya hemen gelir; sonuç belli olana kadar form yerinde kalır.
    final sent = _busy ? null : _sent;
    return AppPage(
      bottom: sent == null
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Hata göndermenindir, notun değil: düğmenin üstünde durur.
                if (_error case final e?)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: FailRow(e),
                  ),
                BButton(
                  'Gönder',
                  busy: _busy,
                  busyLabel: 'Gönderiliyor…',
                  onPressed: _send,
                ),
              ],
            )
          : BButton(
              'Tamam',
              kind: BKind.dark,
              onPressed: () => Navigator.maybePop(context),
            ),
      children: [
        const BackRow(close: true),
        Lead(
          'Öğretmene bildir',
          sent == null ? 'İsteğin öğretmeninin yoklama listesine düşer.' : '',
        ),
        _LessonCard(widget.event),
        if (sent != null) _Sent(sent) else ..._form(),
      ],
    );
  }

  List<Widget> _form() => [
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Ne oldu?'),
        for (final (v, title, sub) in requestReasons) ...[
          const SizedBox(height: 10),
          _Option(
            title,
            sub,
            on: _reason == v,
            onTap: _busy ? null : () => setState(() => _reason = v),
          ),
        ],
      ],
    ),
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppField(
          label: 'Not (isteğe bağlı)',
          controller: _note,
          hint: switch (_reason) {
            'cannot-connect' => 'Örneğin cihazın ağı görünmedi',
            'wrong-record' => 'Doğrusu ne olmalı?',
            _ => 'Örneğin belgemi bölüme verdim',
          },
          lines: 3,
          maxLength: 500, // kuralların sınırı
        ),
        if (_error == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Text(
              _reason == 'excuse'
                  ? 'Sağlık ayrıntısı yazma. İnternet yoksa isteğin telefonunda bekler.'
                  : 'İnternet yoksa isteğin telefonunda bekler; internet gelince burda\'yı bir kez aç.',
              style: T.meta,
            ),
          ),
      ],
    ),
  ];
}

/// İsteğin hangi derse ait olduğu.
class _LessonCard extends StatelessWidget {
  const _LessonCard(this.event);
  final Doc event;
  @override
  Widget build(BuildContext context) {
    final e = event;
    final at = ms(e['startAt']);
    final day = DateTime.fromMillisecondsSinceEpoch(at);
    return BoxCard(
      padding: const EdgeInsets.all(14),
      radius: R.tile,
      child: Row(
        children: [
          CodeBox(hm(at)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${e['title'] ?? e['courseId'] ?? 'Ders'}'.split(' · ').first,
                  style: T.title,
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (e['courseId'] != null) lessonCode(e),
                    if ('${e['roomId'] ?? ''}'.isNotEmpty) '${e['roomId']}',
                    relDay(day),
                  ].join(' · '),
                  style: T.meta,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Tek seçimlik satır: solda dolan daire, seçilince marka halkası (DESIGN.md "Seçenek listesi").
class _Option extends StatelessWidget {
  const _Option(this.title, this.sub, {required this.on, this.onTap});
  final String title;
  final String sub;
  final bool on;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Tappable(
    checked: on,
    onTap: onTap,
    radius: R.row,
    child: AnimatedContainer(
      duration: dur(context, 200),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(R.row),
        boxShadow: shadow,
        border: Border.all(color: on ? C.brand : Colors.transparent, width: 2),
      ),
      child: Row(
        children: [
          AnimatedContainer(
            duration: dur(context, 200),
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: on ? C.brand : C.ctl,
                width: on ? 7.5 : 1.5,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: T.item),
                const SizedBox(height: 1),
                Text(sub, style: T.meta),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Gönderilmiş isteğin durumu: telefonda bekliyor, öğretmende, kayıt düzeltildi ya da kapatıldı.
class _Sent extends StatelessWidget {
  const _Sent(this.sent);
  final MyRequest sent;

  @override
  Widget build(BuildContext context) {
    final r = sent.req;
    final (icon, title, text) = sent.pending
        ? (
            'cloudoff',
            'İsteğin telefonunda',
            'İnternet gelince burda\'yı bir kez aç; uygulama kapalıyken gönderilmez.',
          )
        : switch (r['status']) {
            'fixed' => (
              'check',
              'Kaydın düzeltildi',
              'Öğretmenin isteğine baktı ve yoklamanı düzeltti.',
            ),
            'closed' => (
              'check',
              'Öğretmenin kapattı',
              'İsteğine baktı ve kapattı. Sorun sürüyorsa onunla konuş.',
            ),
            _ => (
              'mail',
              'Öğretmenine gönderildi',
              'Öğretmenin sonuçlandırınca burada görürsün.',
            ),
          };
    String when(Object at) {
      final m = ms(at);
      return '${relDay(DateTime.fromMillisecondsSinceEpoch(m))} ${hm(m)}';
    }

    final facts = [
      if (!sent.pending && r['createdAt'] != null)
        ('Gönderildi', when(r['createdAt'])),
      if (r['closedAt'] != null) ('Sonuçlandı', when(r['closedAt'])),
      (
        'Sebep',
        requestReasons.where((x) => x.$1 == r['reason']).firstOrNull?.$2 ??
            'Belirtilmedi',
      ),
      if ('${r['note'] ?? ''}'.trim() case final n when n.isNotEmpty)
        ('Notun', n),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BoxCard(
          padding: const EdgeInsets.all(20),
          radius: R.hero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: IconDisc(
                  icon,
                  size: 52,
                  icon: 24,
                  bg: sent.pending ? C.soft : C.brandS,
                  fg: sent.pending ? C.ink2 : C.brandD,
                ),
              ),
              const SizedBox(height: 14),
              Semantics(
                header: true,
                liveRegion: true,
                child: Text(title, style: T.h2),
              ),
              const SizedBox(height: 6),
              Text(text, style: T.body.on(C.muted)),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: C.soft,
                  borderRadius: BorderRadius.circular(R.row),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, (k, v)) in facts.indexed) ...[
                      if (i > 0) const SizedBox(height: 10),
                      MergeSemantics(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(k, style: T.meta),
                            Text(v, style: T.item),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
          child: Text(
            'Her ders saati için bir istek gönderebilirsin.',
            style: T.meta,
          ),
        ),
      ],
    );
  }
}
