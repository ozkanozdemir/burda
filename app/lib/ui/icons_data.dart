// Tasarımın ikonları ve cihaz çizimi (design/index.html <symbol>'lerinden üretildi; elle değiştirmeyin,
// tasarım değişince yeniden üretin). İkonlar 24px ızgarada, 1.9 çizgi, yuvarlak uç (DESIGN.md).

const iconPaths = <String, String>{
  'home':
      '<path d="M4 10.5 12 4l8 6.5V19a1 1 0 0 1-1 1h-4.5v-5.5h-5V20H5a1 1 0 0 1-1-1z"/>',
  'cal':
      '<rect x="4" y="5" width="16" height="15" rx="3"/><path d="M8 3v4M16 3v4M4 10h16"/>',
  'chart': '<path d="M5 20V11M12 20V5M19 20v-6"/>',
  'user':
      '<circle cx="12" cy="8.5" r="3.8"/><path d="M4.5 20c1.2-3.6 4-5.4 7.5-5.4s6.3 1.8 7.5 5.4"/>',
  'bell': '<path d="M6 16.5V11a6 6 0 0 1 12 0v5.5l1.5 1.5h-15zM10 20.5h4"/>',
  'search': '<circle cx="11" cy="11" r="6.5"/><path d="m16 16 4 4"/>',
  'wave':
      '<circle cx="12" cy="14" r="1.6"/><path d="M8.6 10.6a4.8 4.8 0 0 1 6.8 0M5.8 7.8a8.8 8.8 0 0 1 12.4 0"/>',
  'arrow': '<path d="M5 12h14M13 6l6 6-6 6"/>',
  'check': '<path d="m5 12.5 4.5 4.5L19 7.5"/>',
  'x': '<path d="M6 6l12 12M18 6 6 18"/>',
  'chev': '<path d="m9 6 6 6-6 6"/>',
  'back': '<path d="m15 6-6 6 6 6"/>',
  'down': '<path d="m6 9 6 6 6-6"/>',
  'filter':
      '<path d="M4 7h10M18 7h2M4 17h4M12 17h8"/><circle cx="16" cy="7" r="2"/><circle cx="10" cy="17" r="2"/>',
  'device':
      '<rect x="4" y="9" width="16" height="10" rx="3.5"/><circle cx="12" cy="14" r="1.6"/><path d="M9 5.5a4.5 4.5 0 0 1 6 0"/>',
  'grid':
      '<rect x="4" y="4" width="16" height="16" rx="3"/><path d="M4 10h16M4 15h16M10 4v16"/>',
  'plus': '<path d="M12 5v14M5 12h14"/>',
  'minus': '<path d="M5 12h14"/>',
  'cloud':
      '<path d="M7.5 18.5a4 4 0 0 1-.6-7.95 5.5 5.5 0 0 1 10.6 1.45 3.3 3.3 0 0 1-.5 6.5z"/>',
  'cloudoff':
      '<path d="M9 6.2a5.5 5.5 0 0 1 8.5 5.8 3.3 3.3 0 0 1 1.6 5.4M15.5 18.5h-8a4 4 0 0 1-1.3-7.8M4 4l16 16"/>',
  'phone':
      '<rect x="7" y="3.5" width="10" height="17" rx="2.5"/><path d="M11 17.5h2"/>',
  'alert': '<path d="M12 4.5 21 19.5H3z"/><path d="M12 10.5v4M12 17.2v.1"/>',
  'wifioff':
      '<path d="M12 18.5v.1M8.6 15a4.8 4.8 0 0 1 5.6-.8M5.6 11.6a9 9 0 0 1 3.4-1.9M15.2 9.8a9 9 0 0 1 3.2 1.8M2.8 8.4A13.4 13.4 0 0 1 6.4 6.3M12.6 5.5a13 13 0 0 1 8.6 2.9M4 4l16 16"/>',
  'download': '<path d="M12 4v11M7 10.5l5 5 5-5M5 20h14"/>',
  'clock': '<circle cx="12" cy="12" r="8"/><path d="M12 8v4.3l2.8 1.7"/>',
  'school':
      '<path d="M3 9.5 12 5l9 4.5-9 4.5zM7 11.5v4.3c1.4 1.3 3 2 5 2s3.6-.7 5-2v-4.3M21 9.5v5"/>',
  'book':
      '<path d="M5 5.5A1.5 1.5 0 0 1 6.5 4H19v13H6.5A1.5 1.5 0 0 0 5 18.5zM5 18.5A1.5 1.5 0 0 0 6.5 20H19"/>',
  'gear':
      '<circle cx="12" cy="12" r="3"/><path d="M12 3.5v2M12 18.5v2M3.5 12h2M18.5 12h2M6 6l1.4 1.4M16.6 16.6 18 18M6 18l1.4-1.4M16.6 7.4 18 6"/>',
  'tap':
      '<path d="M9 11V6.5a1.5 1.5 0 0 1 3 0V11l4.6.9a2 2 0 0 1 1.6 2.2l-.6 4.4a2 2 0 0 1-2 1.7H11a2 2 0 0 1-1.6-.8L6.3 15.3a1.5 1.5 0 0 1 2.2-2L9 14"/>',
  'sync':
      '<path d="M19 8a7.5 7.5 0 0 0-13.3 1.2M5 16a7.5 7.5 0 0 0 13.3-1.2M19 4v4h-4M5 20v-4h4"/>',
  'signal': '<path d="M5 18v-2M10 18v-5M15 18v-8M20 18V7"/>',
  'wifi':
      '<path d="M12 18.5v.1M8.6 15a4.8 4.8 0 0 1 6.8 0M5.6 11.6a9 9 0 0 1 12.8 0M2.8 8.4a13.4 13.4 0 0 1 18.4 0"/>',
  'bat':
      '<rect x="3" y="8" width="16" height="9" rx="2.5"/><path d="M21.5 11v3"/><rect x="5.5" y="10.5" width="9" height="4" rx="1" fill="currentColor" stroke="none"/>',
  'users':
      '<circle cx="9" cy="8.5" r="3.3"/><path d="M3 19c.9-3 3.2-4.6 6-4.6s5.1 1.6 6 4.6M15.5 5.4a3.2 3.2 0 0 1 0 6.2M17.6 14.6c1.7.6 2.8 2 3.4 4.4"/>',
  'globe':
      '<circle cx="12" cy="12" r="8"/><path d="M4 12h16M12 4c2.2 2.3 3.2 5 3.2 8s-1 5.7-3.2 8c-2.2-2.3-3.2-5-3.2-8s1-5.7 3.2-8z"/>',
  'shield':
      '<path d="M12 3.5 19 6v5.5c0 4.2-2.9 7.6-7 9-4.1-1.4-7-4.8-7-9V6z"/><path d="m9 12 2 2 4-4"/>',
  'logout':
      '<path d="M14 5h4a1 1 0 0 1 1 1v12a1 1 0 0 1-1 1h-4M10 8l-4 4 4 4M6 12h9"/>',
  'door':
      '<path d="M6 20V5.5A1.5 1.5 0 0 1 7.5 4h9A1.5 1.5 0 0 1 18 5.5V20M3.5 20h17M14.5 12v.1"/>',
  'hand':
      '<path d="M12 4v8M8.5 6v6.5M15.5 6v7M5 10v4.5a6.5 6.5 0 0 0 13 0V9"/>',
  'mail':
      '<rect x="3.5" y="5.5" width="17" height="13" rx="2.5"/><path d="m4.5 7 7.5 6 7.5-6"/>',
  'lock':
      '<rect x="5" y="10.5" width="14" height="10" rx="2.5"/><path d="M8.5 10.5V8a3.5 3.5 0 0 1 7 0v2.5M12 15v1.5"/>',
};

const deviceSvg =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 120"><defs><linearGradient id="gTop" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFFFFF"/><stop offset="1" stop-color="#E4ECF8"/></linearGradient> <linearGradient id="gSide" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#C7D3E6"/><stop offset="1" stop-color="#A3B3CC"/></linearGradient> <radialGradient id="gLed" cx=".42" cy=".38" r=".62"><stop offset="0" stop-color="#8EB1FF"/><stop offset=".5" stop-color="#2466F5"/><stop offset="1" stop-color="#1A4FDB"/></radialGradient></defs><ellipse cx="60" cy="104" rx="44" ry="7" fill="#1A4FDB" opacity=".13"/> <rect x="16" y="40" width="88" height="60" rx="24" fill="url(#gSide)"/> <rect x="16" y="27" width="88" height="64" rx="24" fill="url(#gTop)"/> <rect x="16.75" y="27.75" width="86.5" height="62.5" rx="23.25" fill="none" stroke="#fff" stroke-width="1.5"/> <circle cx="60" cy="55" r="18" fill="#E8F0FF"/> <circle cx="60" cy="55" r="10.5" fill="url(#gLed)"/> <circle cx="56.5" cy="51.5" r="3" fill="#fff" opacity=".75"/> <rect x="44" y="79" width="32" height="3.5" rx="1.75" fill="#C2CDDF"/></svg>';
