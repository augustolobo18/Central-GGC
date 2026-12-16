/* Utilitários comuns das páginas (sem dependências). Expõe em window.GGC:

   GGC.esc(texto)            -> texto seguro para pôr dentro de HTML
   GGC.iniciais(nome)        -> "Ana Souza" -> "AS"; "joao.silva" -> "JS"; vazio -> "?"
   GGC.nomeCurto(p)          -> como a pessoa aparece no topo e nas listas: o apelido ou, sem apelido, o primeiro nome
   GGC.corAvatar(numero)     -> cor fixa do avatar sem foto, pelo número da urna (sem número: a primeira)
   GGC.avatarHtml(p, classe) -> <img> com a foto ou <span> colorido com as iniciais
                                p = { foto_url, nome, numero } (aceita também p.foto) */
(function () {
  const CORES_AVATAR = ['#2F5D8A', '#7A3E8E', '#A0442C', '#2E7D5B', '#8A6A1F', '#3B4A9C', '#9C2F5A', '#256C78', '#5E6B21', '#6B3FA0'];
  const MAPA = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' };

  const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => MAPA[c]);

  function iniciais(nome) {
    const p = String(nome || '').trim().split(/[\s._-]+/).filter(Boolean);
    if (!p.length) return '?';
    return (p[0][0] + (p.length > 1 ? p[p.length - 1][0] : '')).toUpperCase();
  }

  function corAvatar(numero) {
    const n = parseInt(numero, 10);
    return CORES_AVATAR[(isNaN(n) ? 0 : n) % CORES_AVATAR.length];
  }

  function avatarHtml(p, classe) {
    const foto = p.foto_url || p.foto;
    return foto
      ? `<img class="${classe}" src="${esc(foto)}" alt="">`
      : `<span class="${classe}" aria-hidden="true" style="background:${corAvatar(p.numero)}">${esc(iniciais(p.nome))}</span>`;
  }

  const nomeCurto = (p) => (p.apelido || String(p.nome || '').split(' ')[0] || '').trim();

  window.GGC = Object.assign(window.GGC || {}, { esc, iniciais, nomeCurto, corAvatar, avatarHtml });
})();
