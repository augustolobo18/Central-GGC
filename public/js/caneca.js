/* Desenho da caneca de cerveja (visual em css/caneca.css), posto atrás do conteúdo de cada .caneca.
   Carregar no <body>, logo depois da caneca: assim ela já aparece desenhada na primeira pintura. */
(function () {
  const DESENHO = `
    <div class="caneca-alca" aria-hidden="true"></div>
    <div class="caneca-corpo" aria-hidden="true">
      <div class="reflexo reflexo-1"></div>
      <div class="reflexo reflexo-2"></div>
      <div class="base"></div>
    </div>
    <div class="espuma" aria-hidden="true"></div>
    <svg class="espuma-contorno" aria-hidden="true" viewBox="0 0 360 46" preserveAspectRatio="none"><path d="M1.5 46 L1.5 26 C1.5 14 12 8 24 12 C28 2 48 -2 58 8 C66 0 86 0 92 10 C100 2 122 2 128 12 C136 0 160 -2 168 8 C178 0 200 2 206 12 C214 4 236 4 242 12 C250 2 274 0 282 10 C290 2 312 4 318 14 C326 6 346 8 350 16 C356 18 358.5 22 358.5 28 L358.5 46" fill="none" stroke="#0b2a4a" stroke-width="3" stroke-linecap="round" stroke-linejoin="round" vector-effect="non-scaling-stroke"/></svg>
    <div class="suor" aria-hidden="true"></div>`;
  document.querySelectorAll('.caneca').forEach((c) => c.insertAdjacentHTML('afterbegin', DESENHO));
})();
