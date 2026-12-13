import 'package:flutter/material.dart';

import '../staff/data.dart' show Doc, ms;
import '../ui/reasons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'data.dart';

// Öğretmene bildir (design/index.html 6a2): Bağlanamadı ve Ders detayı ekranlarından açılır.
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

  /// Bu derse daha önce gönderilmiş istek (öğrenci başına bir istek; ikincisini kurallar reddeder).
  Doc? _sent;

  @override
  void initState() {
    super.initState();
    myRequest(widget.event['id'] as String).then((r) {
      if (mounted && r != null) setState(() => _sent = r);
    }, onError: (_) {});
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // İnternet yoksa Firestore isteği telefonda tutar, bağlanınca gönderir; beklemeden kapanır.
      sendRequest(
        widget.event['id'] as String,
        _reason,
        _note.text,
      ).catchError((_) {});
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('İsteğin öğretmenine gönderildi.')),
      );
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.event;
    final start = DateTime.fromMillisecondsSinceEpoch(ms(e['startAt']));
    return Scaffold(
      body: AppScreen(
        plain: true,
        child: Column(
          children: [
            Row(
              children: [
                RoundButton(
                  'x',
                  label: 'Kapat',
                  onTap: () => Navigator.pop(context),
                ),
                Expanded(
                  child: Text(
                    'Öğretmene bildir',
                    textAlign: TextAlign.center,
                    style: t(18, w: FontWeight.w800),
                  ),
                ),
                const SizedBox(width: 44),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(22),
                      boxShadow: shadow,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${e['title'] ?? e['courseId']}'.split(' · ').first,
                          style: t(17, w: FontWeight.w800),
                        ),
                        Text(
                          '${'${e['courseId'] ?? ''}'.toUpperCase()} · ${dayMonth(start)} ${hm(ms(e['startAt']))} · ${e['roomId'] ?? ''}',
                          style: t(
                            13,
                            w: FontWeight.w600,
                            c: C.muted,
                            num: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 8),
                    child: Text(
                      'Ne oldu?',
                      style: t(13, w: FontWeight.w700, c: C.ink2),
                    ),
                  ),
                  for (final (v, title, sub) in requestReasons)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: GestureDetector(
                        onTap: () => setState(() => _reason = v),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            boxShadow: shadow,
                            border: Border.all(
                              color: _reason == v
                                  ? C.brand
                                  : Colors.transparent,
                              width: 2,
                            ),
                          ),
                          child: Row(
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                width: 22,
                                height: 22,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: _reason == v ? C.brand : C.ctl,
                                    width: _reason == v ? 7 : 1.5,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      title,
                                      style: t(14.5, w: FontWeight.w800),
                                    ),
                                    Text(
                                      sub,
                                      style: t(
                                        12.5,
                                        w: FontWeight.w500,
                                        c: C.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 10),
                  AppField(
                    label: 'Not',
                    controller: _note,
                    hint: 'İsteğe bağlı, kısa bir not',
                  ),
                  const SizedBox(height: 14),
                  const AppNote(
                    'İnternet yoksa istek telefonunda bekler, bağlanınca öğretmenin yoklama listesine düşer.',
                    icon: 'cloudoff',
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        _error!,
                        style: t(14, w: FontWeight.w700, c: C.bad),
                      ),
                    ),
                ],
              ),
            ),
            if (_sent != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: AppNote(switch (_sent!['status']) {
                  'open' =>
                    'Bu ders için isteğin öğretmenine gönderildi; öğretmen bakınca kapanır.',
                  'fixed' => 'Öğretmenin isteğine baktı ve kaydını düzeltti.',
                  _ => 'Öğretmenin isteğine baktı ve kapattı.',
                }, icon: 'check'),
              ),
            SizedBox(
              width: double.infinity,
              child: BButton(
                'Gönder',
                busy: _busy,
                onPressed: _sent == null ? _send : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
