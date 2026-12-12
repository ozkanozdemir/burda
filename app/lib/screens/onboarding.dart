import 'package:flutter/material.dart';

import '../session.dart';
import '../ui/reasons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

// İlk açılışın kalan adımları: aydınlatma, öğrenci numarası, telefonu eşleştir (design/index.html 1b2, 1c, 1d).

class _Step extends StatelessWidget {
  const _Step({
    required this.step,
    required this.children,
    required this.button,
  });
  final int step;
  final List<Widget> children;
  final Widget button;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: AppScreen(
      child: Column(
        children: [
          Row(
            children: [
              RoundButton(
                'logout',
                label: 'Çıkış yap',
                onTap: () => Session.instance.signOut(),
              ),
              const Spacer(),
              StepDots(step),
            ],
          ),
          const SizedBox(height: 22),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: children,
            ),
          ),
          SizedBox(width: double.infinity, child: button),
        ],
      ),
    ),
  );
}

/// KVKK aydınlatması: ne tutulur, ne tutulmaz, ne zaman silinir. İşaretlenmeden devam edilmez.
class ConsentScreen extends StatefulWidget {
  const ConsentScreen({super.key});
  @override
  State<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends State<ConsentScreen> {
  bool _ok = false;

  Widget _col(String title, List<String> items, {required bool kept}) =>
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: t(13, w: FontWeight.w800, c: kept ? C.ink : C.muted),
            ),
            const SizedBox(height: 8),
            for (final i in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Row(
                  children: [
                    BIcon(
                      kept ? 'check' : 'x',
                      size: 16,
                      color: kept ? C.okInk : C.muted,
                      stroke: 2.4,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        i,
                        style: t(
                          13.5,
                          w: FontWeight.w600,
                          c: kept ? C.ink : C.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => _Step(
    step: 2,
    button: BButton(
      'Devam',
      trailing: 'arrow',
      onPressed: _ok ? () => Session.instance.acceptConsent() : null,
    ),
    children: [
      const Lead(
        'Verilerin ne için kullanılır?',
        'Yalnızca yoklama için. Veri sorumlusu üniversiten; burda onun adına işler.',
      ),
      const SizedBox(height: 18),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: shadow,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _col('Tutulur', const [
              'Ad ve numara',
              'Bölüm, e-posta',
              'Ders kayıtları',
              'Yoklamaların',
              'Telefon anahtarı',
            ], kept: true),
            const SizedBox(width: 12),
            _col('Tutulmaz', const [
              'Konumun',
              'MAC adresi',
              'Rehberin',
              'Fotoğrafların',
            ], kept: false),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Text(
          'Dönem sonundan bir yıl sonra silinir.',
          style: t(13, c: C.muted),
        ),
      ),
      const SizedBox(height: 16),
      GestureDetector(
        onTap: () => setState(() => _ok = !_ok),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            boxShadow: shadow,
          ),
          child: Row(
            children: [
              Semantics(
                checked: _ok,
                label: 'Aydınlatma metnini okudum',
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _ok ? C.brand : Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: _ok ? null : Border.all(color: C.ctl, width: 1.5),
                  ),
                  child: _ok
                      ? const BIcon(
                          'check',
                          size: 16,
                          color: Colors.white,
                          stroke: 3,
                        )
                      : null,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'Aydınlatma metnini okudum.',
                style: t(14.5, w: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

/// Öğrenci numarası: bir kez yazılır; şimdilik doğrulanmaz (K1).
class StudentNoScreen extends StatefulWidget {
  const StudentNoScreen({super.key});
  @override
  State<StudentNoScreen> createState() => _StudentNoScreenState();
}

class _StudentNoScreenState extends State<StudentNoScreen> {
  final _no = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Session.instance.claimNo(_no.text);
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _Step(
    step: 3,
    button: BButton('Devam', trailing: 'arrow', busy: _busy, onPressed: _go),
    children: [
      const Lead(
        'Öğrenci numaran',
        'Bir kez yazarsın. Dersin listesinde bu numarayla yer alırsın.',
      ),
      const SizedBox(height: 18),
      AppField(
        label: 'Öğrenci numarası',
        controller: _no,
        big: true,
        keyboard: TextInputType.number,
        onSubmitted: (_) => _go(),
      ),
      const SizedBox(height: 16),
      const AppNote(
        'Numara şimdilik doğrulanmaz. Yanlış yazarsan yoklaman başkasının adına düşer; dikkatli yaz.',
      ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: 14, left: 4),
          child: Text(
            _error!,
            style: t(14, w: FontWeight.w700, c: C.bad),
          ),
        ),
    ],
  );
}

/// Telefonu eşleştir: anahtar bu telefonda üretilir, açık anahtarı öğrenciye kaydedilir (registerPhone).
class PairScreen extends StatefulWidget {
  const PairScreen({super.key});
  @override
  State<PairScreen> createState() => _PairScreenState();
}

class _PairScreenState extends State<PairScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Session.instance.pair();
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Session.instance;
    return _Step(
      step: 4,
      button: BButton(
        'Eşleştir ve başla',
        trailing: 'arrow',
        busy: _busy,
        onPressed: _go,
      ),
      children: [
        Center(
          child: Container(
            width: 96,
            height: 96,
            margin: const EdgeInsets.only(bottom: 18),
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: shadow,
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                const BIcon('phone', size: 40, color: C.brandD),
                Positioned(
                  right: 14,
                  bottom: 14,
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: C.ok,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 3),
                    ),
                    child: const BIcon('check', size: 14, stroke: 3),
                  ),
                ),
              ],
            ),
          ),
        ),
        const Lead(
          'Bu telefonu eşleştir',
          'Yoklamayı eşleşmiş telefonun verir. Telefon değiştirirsen yenisini eşleştirirsin; eskisi kaldırılır.',
          center: true,
        ),
        const SizedBox(height: 18),
        CheckRow('Hesap hazır', sub: '${s.email} · ${s.sid}'),
        const SizedBox(height: 8),
        const CheckRow(
          'Telefon anahtarı',
          sub: 'Bu telefonda üretilir, telefondan çıkmaz',
          kind: CheckKind.todo,
          icon: 'lock',
        ),
        const SizedBox(height: 8),
        const CheckRow(
          'Yerel ağ izni',
          sub: 'Cihaza bağlanırken telefon bir kez sorar',
          kind: CheckKind.todo,
          icon: 'wave',
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 14, left: 4),
            child: Text(
              _error!,
              style: t(14, w: FontWeight.w700, c: C.bad),
            ),
          ),
      ],
    );
  }
}
