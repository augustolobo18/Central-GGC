# Central GGC — diretrizes

## Textos da interface

- Não usar "galera" nos textos das telas (ex.: "palpites da galera", "Ver galera"). Prefira termos neutros e diretos: "outros palpites", "os outros membros", "todo mundo".

## Git

- Alterações pequenas (ajuste de texto, correção pontual) vão direto na `main`, sem branch.
- Quando usar um branch, depois do merge na `main` apague o branch (local e no GitHub).

## Topo das páginas

- O cabeçalho (Voltar · ações · avatar · Sair) é um componente único: `public/js/topo.js`. Toda página com usuário logado usa `<header class="ggc-topo" data-voltar="..." data-voltar-texto="...">` em vez de montar o próprio. Telas azuis usam também a classe `ggc-topo-largo`; telas de admin usam `data-tema="claro"`.
- Mudou `js/auth.js` ou `js/topo.js`? Suba o `?v=` em todas as páginas que carregam o arquivo.
