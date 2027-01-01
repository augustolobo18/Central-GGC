# Central GGC — diretrizes

## Textos da interface

- Não usar "galera" nos textos das telas (ex.: "palpites da galera", "Ver galera"). Prefira termos neutros e diretos: "outros palpites", "os outros membros", "todo mundo".

## Git

- Alterações pequenas (ajuste de texto, correção pontual) vão direto na `main`, sem branch.
- Quando usar um branch, depois do merge na `main` apague o branch (local e no GitHub).
- Toda mensagem de commit começa com um prefixo: `fix:`, `feat:`, `perf:`, `refactor:`, `docs:`, `test:` ou `chore:` (ex.: `fix: foto dos Resultados vem do cadastro`).

## Tema claro e escuro

- O site tem tema claro (padrão) e escuro. O membro escolhe no menu do avatar: Claro, Escuro ou Celular (segue o aparelho). Fica em `localStorage 'ggc-tema'`.
- Todas as cores ficam em `public/css/tema.css`: valores do claro em `:root` e do escuro em `html[data-tema="escuro"]`. `public/js/tema.js` põe o `data-tema` no `<html>` antes de pintar.
- Cor que muda com o tema não fica solta na página: use `var(--...)` de `tema.css` (cor fixa nos dois temas, como branco sobre o card azul, pode ficar). Cor nova entra lá nos dois blocos. No SVG, use `style="stroke:var(--ink)"` ou `currentColor`.
- Mudar o escuro não pode mexer no claro: os valores de `:root` são os do visual claro original.
- Toda página nova leva no `<head>`, logo após o viewport:
  `<meta name="color-scheme" content="light dark">`,
  `<style>:root{color-scheme:only light}@media (prefers-color-scheme:dark){:root{color-scheme:only light}}</style>`,
  `<link rel="stylesheet" href="css/tema.css?v=N">` e `<script src="js/tema.js?v=N"></script>`.
  O meta e o `only light` impedem o Samsung Internet de escurecer o site por conta própria; o escuro de verdade vem só do `tema.css`.

## A página não se mexe ao tocar

- Tocar em algo (trocar o ano, um filtro, salvar) nunca pode mover a página: tudo fica no mesmo lugar para quem está olhando. Só se mexe o que é de propósito, como abrir "Outros anos" ou o "Ver outros" do Bolão, que sobe até o palpite.
- Bloco que troca de conteúdo no meio da página guarda o próprio espaço no CSS: `min-height` com a altura do maior texto ou `visibility:hidden` no lugar de `display:none`. Se ele some de verdade, o que a pessoa toca fica acima dele (ex.: "Outros anos" vem antes do registrar em `js/contador.js`). Card centralizado na tela começa em altura fixa e só cresce para baixo (`css/acesso.css`).
- Item escolhido muda de cor, não de largura nem de peso da fonte.
- `js/parado.js` é a rede de proteção para o resto (lista que encurta, resposta do banco que chega depois do toque). Toda página com conteúdo que muda ao toque carrega no `<head>`, depois do `js/util.js`. Rolagem de propósito logo depois de um toque: chame `GGC.parado.soltar()` antes.
- `focus()` chamado pelo código depois de um toque leva `{ preventScroll: true }`.

## Topo das páginas

- O cabeçalho (Voltar · ações · avatar · Sair) é um componente único: `public/js/topo.js` (o visual fica em `css/componentes.css`). Toda página com usuário logado usa `<header class="ggc-topo" data-voltar="..." data-voltar-texto="...">` em vez de montar o próprio. Telas azuis usam também a classe `ggc-topo-largo`; telas de admin usam `data-ambiente="admin"`.
- Mudou `js/auth.js` ou `js/topo.js`? Suba o `?v=` em todas as páginas que carregam o arquivo.
- A conta logada fica guardada no aparelho (`localStorage 'ggc-conta'`, em `js/auth.js`): a página abre sem esperar o banco e a conta é conferida em segundo plano (papel mudou ou conta sumiu: recarrega). Sair limpa. Logo depois do login, use `GGC.sessaoAtual({ fresca: true })`.

## Cache e arquivos

- O `public/vercel.json` põe cache de 1 ano em `js/`, `css/` e `assets/` (fica em `public/` porque é o Root Directory da Vercel; na raiz do repositório seria ignorado). O navegador só busca de novo quando o endereço muda, por isso todo arquivo de `js/` e `css/` é carregado com `?v=N`. Mudou o arquivo e esqueceu de subir o `?v=` em todas as páginas que o carregam? Quem já abriu o site continua com a versão velha.
- Arquivo de `assets/` que mudar ganha nome novo (ou `?v=` em quem o usa).
- Nada vem de outro site: sem Google Fonts e sem script de CDN. Fontes em `assets/fontes/` (declaradas em `css/fontes.css`) e bibliotecas em `js/vendor/`, com a versão no nome do arquivo (`supabase-js-2.45.4.js`); trocar de versão é arquivo novo.
- Fotos dos participantes: `admin-contas.html` reduz no aparelho antes de enviar (menor lado de 384 px, WebP, nome terminando em `-mini.webp`, cache de 1 ano). Não envie a foto original para o Storage.
- A foto de cada pessoa fica num lugar só: `contas.foto_url`. Nenhuma outra tabela guarda cópia do endereço; quem precisa da foto guarda o `conta_id` e busca no cadastro (os Resultados fazem isso em `apuracao_painel()`). Assim, trocar ou remover a foto vale no site inteiro e o arquivo antigo pode ser apagado do Storage.

## Peças compartilhadas

Antes de copiar CSS ou JS de outra página, use a peça pronta:

- `css/tema.css` e `js/tema.js`: cores dos dois temas e a escolha do tema (ver acima).
- `css/fontes.css`: as fontes do site (Inter, Space Grotesk, Nunito, Lilita One). Toda página com texto carrega no `<head>`; a página só baixa a família que usa.
- `css/membro.css`: base das telas azuis (body; card de vidro `class="vidro"`, mais `vidro-forte` e/ou `vidro-flutua`; título amarelo `titulo-marca`; botão amarelo `btn-amarelo`). Carregar logo depois do `tema.css`; a página só define tamanhos, margens e espaçamentos.
- `css/acesso.css` e `js/acesso.js`: o que login e nova senha têm em comum (formulário, olho da senha, aviso de erro com `GGC.acesso.erro(msg, ok)`).
- `css/contador.css` e `js/contador.js`: o Cervejômetro e o Cagômetro são o mesmo contador (registrar, ranking opcional, ano a ano, popups). A página só traz o desenho do total e chama `GGC.contador({...})` com os textos e as funções do banco. Mudança na lógica vale para os dois.
- `css/caneca.css` e `js/caneca.js`: o desenho da caneca de cerveja, no card do menu e no total do Cervejômetro. A página traz só o `.caneca` com o conteúdo, carrega o script logo depois dele e define margens e espaçamentos.
- `css/atalho.css` e `js/atalho.js`: botão e popup "Registrar pelo iPhone", só no Cervejômetro e só no iPhone (chave pessoal para o app Atalhos).
- `css/cadastro.css` e `js/cadastro.js`: Categorias e Competições são o mesmo cadastro em lista (buscar, ordenar, criar, editar, excluir). A página traz o HTML e chama `GGC.cadastro({...})` com a tabela, os textos e o que é só dela.
- `js/fundo.js`: fundo de água azul das telas azuis (só carregar no `<head>`, não precisa de HTML).
- `css/componentes.css`: o visual do topo, do menu da conta e do aviso (os scripts só montam o HTML). Toda página que carrega `js/auth.js` põe no fim do `<head>`, depois do `<style>` dela.
- `js/aviso.js`: aviso flutuante (toast). `GGC.avisar('Salvo.')`, `GGC.avisar('Erro…', { erro: true })` ou com `{ desfazer: fn }`.
- `js/modal.js`: modal das telas de admin, em cima do `<dialog>`. HTML `<dialog class="fundo-modal" id="...">` com o card `.modal` dentro; `GGC.modal.abrir(id, { foco, aoFechar })` e `GGC.modal.fechar(id, { foco })`. Botão com `data-fechar`, clique no fundo e Esc já fecham; `aoFechar` roda em todos os casos.
- `js/util.js`: `GGC.esc`, `GGC.iniciais`, `GGC.nomeCurto` (apelido ou primeiro nome, como no topo), `GGC.corAvatar` e `GGC.avatarHtml` (foto ou iniciais coloridas pelo número). Carregar antes do `js/topo.js`, que usa o `nomeCurto`.
- `css/admin.css`: base das telas de admin (cores, cards, botões, campos, listas, modais). A página só traz no `<style>` o que é dela.
- Mudou algum desses arquivos? Suba o `?v=` em todas as páginas que o carregam (ver "Cache e arquivos").

## Banco (Supabase)

- Mudança no banco é migração numerada em `supabase/` (`NN_nome.sql`, que dá para rodar de novo sem estragar), com o teste dela em `supabase/99_checks.sql`.
- `supabase/atual/` tem o retrato do banco por domínio (contas, awards, cervejas, cagometro, bolão), só para ler: é ali que se vê como cada função está hoje, sem somar as migrações. Mudou tabela, função, policy ou grant? Rode `supabase/atual/gerar.sql` e troque os arquivos pelo resultado, no mesmo commit da migração.
- Regra de data fica só no banco (`hoje_brasilia()`, `ano_brasilia()`, `futebol_aberto()`): a tela usa o que a função de painel devolve (ano atual, aberto, dias que faltam) e não calcula data.
