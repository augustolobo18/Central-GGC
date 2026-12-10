# Central GGC — diretrizes

## Textos da interface

- Não usar "galera" nos textos das telas (ex.: "palpites da galera", "Ver galera"). Prefira termos neutros e diretos: "outros palpites", "os outros membros", "todo mundo".

## Git

- Alterações pequenas (ajuste de texto, correção pontual) vão direto na `main`, sem branch.
- Quando usar um branch, depois do merge na `main` apague o branch (local e no GitHub).

## Topo das páginas

- O cabeçalho (Voltar · ações · avatar · Sair) é um componente único: `public/js/topo.js`. Toda página com usuário logado usa `<header class="ggc-topo" data-voltar="..." data-voltar-texto="...">` em vez de montar o próprio. Telas azuis usam também a classe `ggc-topo-largo`; telas de admin usam `data-tema="claro"`.
- Mudou `js/auth.js` ou `js/topo.js`? Suba o `?v=` em todas as páginas que carregam o arquivo.

## Peças compartilhadas

Antes de copiar CSS ou JS de outra página, use a peça pronta:

- `js/fundo.js`: fundo de água azul das telas azuis (só carregar no `<head>`, não precisa de HTML).
- `js/aviso.js`: aviso flutuante (toast). `GGC.avisar('Salvo.')`, `GGC.avisar('Erro…', { erro: true })` ou com `{ desfazer: fn }`.
- `js/util.js`: `GGC.esc`, `GGC.iniciais`, `GGC.corAvatar` e `GGC.avatarHtml` (foto ou iniciais coloridas pelo número).
- `css/admin.css`: base das telas de admin (cores, cards, botões, campos, listas, modais). A página só traz no `<style>` o que é dela.
- Mudou algum desses arquivos? Suba o `?v=` em todas as páginas que o carregam.
