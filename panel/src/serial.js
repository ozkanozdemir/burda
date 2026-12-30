// Kartla USB üzerinden konuşur (Web Serial; Chrome ve Edge). Komutlar satır satır gider, cevap kartın seri çıktısından
// okunur (firmware/src/main.cpp komutları). Panel cihaz anahtarını yalnızca provisionDevice'a aktarır, saklamaz (PROJE.md §8).

export const serialSupported = () => typeof navigator !== 'undefined' && 'serial' in navigator;

/** `status` çıktısı: cihaz kimliği, oturum, anahtar sürümü (yoksa 0) ve yoklama ağının adı. */
export function parseStatus(text) {
  const id = /burda (\S+)\s+etkinlik (\S*)/.exec(text);
  const key = /anahtar\s+kv=(\d+)/.exec(text);
  const ap = /^\s+ağ\s+(.+?) \(şifre \d+ karakter\)/m.exec(text);
  return {
    deviceId: id?.[1] ?? null,
    eventId: id?.[2] || null,
    kv: key ? Number(key[1]) : 0,
    hasKey: !!key,
    ssid: ap?.[1] ?? null,
    clockOk: /^\s+saat\s+\d{4}-/m.test(text),
  };
}

/** `key new` çıktısı: "KEY kv=2 <base64>". */
export function parseKey(text) {
  const m = /^KEY kv=(\d+) ([A-Za-z0-9+/=]{44})\s*$/m.exec(text);
  return m ? { kv: Number(m[1]), key: m[2] } : null;
}

export class DeviceLink {
  /** Tarayıcı port seçicisini açar (kullanıcı hareketiyle çağrılmalı) ve 115200 baud bağlanır. */
  static async open() {
    const port = await navigator.serial.requestPort();
    await port.open({ baudRate: 115200 });
    const link = new DeviceLink(port);
    // Port açılınca kart yeniden başlayabilir; açılış yazıları bitsin.
    await link.settle();
    return link;
  }

  constructor(port) {
    this.port = port;
    this.out = '';
    this.waiters = [];
    this.closed = false;
    const enc = new TextEncoderStream();
    this.pipe = enc.readable.pipeTo(port.writable).catch(() => {});
    this.writer = enc.writable.getWriter();
    this.reading = this.readLoop();
  }

  async readLoop() {
    const dec = new TextDecoderStream();
    const done = this.port.readable.pipeTo(dec.writable).catch(() => {});
    this.reader = dec.readable.getReader();
    try {
      for (;;) {
        const { value, done: end } = await this.reader.read();
        if (end) break;
        this.out += value;
        for (const w of [...this.waiters]) w();
      }
    } catch {
      // port kapandı ya da kablo çıktı
    } finally {
      this.closed = true;
      for (const w of [...this.waiters]) w();
      await done;
    }
  }

  /** Çıktı bir süre sessiz kalana kadar bekler (açılış yazıları). */
  async settle(quietMs = 700, maxMs = 4000) {
    const start = Date.now();
    let last = this.out.length;
    let since = Date.now();
    while (Date.now() - start < maxMs) {
      await new Promise((r) => setTimeout(r, 100));
      if (this.out.length !== last) {
        last = this.out.length;
        since = Date.now();
      } else if (Date.now() - since >= quietMs) break;
    }
  }

  /** Komutu gönderir, cevapta `re` görünene (ya da süre dolana) kadar bekler; komuttan sonraki çıktıyı döner. */
  async command(cmd, re, ms = 4000) {
    const gone = () => Object.assign(new Error('Kart bağlantısı koptu.'), { reason: 'serial-closed' });
    if (this.closed) throw gone();
    const from = this.out.length;
    await this.writer.write(`${cmd}\n`).catch(() => Promise.reject(gone()));
    return new Promise((resolve, reject) => {
      const check = () => {
        const text = this.out.slice(from);
        if (re.test(text)) {
          done();
          // Satırın geri kalanı da gelsin.
          setTimeout(() => {
            const reply = this.out.slice(from);
            this.out = ''; // anahtar satırı bellekte kalmasın
            resolve(reply);
          }, 150);
        } else if (this.closed) {
          done();
          reject(gone());
        }
      };
      const timer = setTimeout(() => {
        done();
        reject(Object.assign(new Error(`Kart cevap vermedi (${cmd.split(' ')[0]}).`), { reason: 'serial-timeout' }));
      }, ms);
      const done = () => {
        clearTimeout(timer);
        this.waiters = this.waiters.filter((w) => w !== check);
      };
      this.waiters.push(check);
      check();
    });
  }

  async status() {
    return parseStatus(await this.command('status', /bellek/, 5000));
  }

  async close() {
    // Kablo çıkmışsa ilk adımlar hata verir; port yine de kapatılır, yoksa aynı kart yeniden açılamaz.
    await this.reader?.cancel().catch(() => {});
    await this.writer.close().catch(() => {});
    await this.pipe;
    await this.reading; // port, akışları bırakılmadan kapanmaz
    await this.port.close().catch(() => {});
  }
}
