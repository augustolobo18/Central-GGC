# Central GGC

Site do GGC, com os apps do grupo:

- **GGC Awards**: votação anual com urna estilo brasileira (voto único e secreto), categorias com o grande prêmio **GGC Of The Year**, CRUDs de admin e apuração ao vivo com histórico por ano.
- **Cervejas**: contador de cervejas do grupo, com total por ano e ranking por membro.
- **Bolão**: palpites de campeão nas principais competições de futebol, abertos em janeiro de cada ano.

Base técnica:

- Front: HTML + CSS + JavaScript puro (sem framework, sem build), em `public/`.
- Back: Supabase (Auth, Postgres com RLS e funções, Storage, Realtime), SQL em `supabase/`.
- Participantes = candidatos: uma conta só (`contas`) é votante e candidata. Quem tem número aparece na urna. Ninguém vota em si mesmo.

## Papéis

| Papel | Pode |
|-------|------|
| `votante` | Entrar, ver o início e votar na urna |
| `admin` | Tudo do votante + participantes, categorias, edição (ano, abrir/encerrar) e apuração |
| `dev` | Tudo do admin. Só existe via SQL: nenhum admin cria, rebaixa ou remove um `dev` |

## Setup do banco

O projeto Supabase é `cftzrevmsucsvkgnqpct`. Rode os arquivos de `supabase/` nesta ordem (SQL Editor, `supabase db push` ou via MCP com `apply_migration`):

1. `01_schema.sql` a `29_menu_leve.sql`, na ordem dos números
2. `99_checks.sql` (verificações; roda com rollback)

Para ler como o banco está hoje, sem somar as migrações, abra `supabase/atual/` (um arquivo por domínio: contas, awards, cervejas, cagometro, bolão). É só leitura: gerado do banco por `supabase/atual/gerar.sql`, de novo a cada migração.

Todos são idempotentes. O `04_seed.sql` cria a conta `dev` com o e-mail placeholder `SEU_EMAIL_AQUI`. Troque pelo seu e-mail real **só no banco** (nunca em arquivo versionado):

```sql
update public.contas set email = lower('seu@email.com') where email = lower('SEU_EMAIL_AQUI');
```

## Passos no dashboard do Supabase (manuais)

O SQL não configura o Auth. Faça uma vez:

1. **Authentication > Hooks > Before User Created**: ative, tipo *Postgres function*, função `public.hook_so_convidados`. Sem isso qualquer pessoa consegue criar conta (mesmo assim ela fica sem papel e o RLS nega tudo, mas ligue o hook). Se não puder ligar o hook, use o trigger alternativo comentado no fim de `02_functions.sql`.
2. **Authentication > Providers > Email**: desligue **Confirm email**. O cadastro devolve sessão na hora.
3. **Authentication > URL Configuration**:
   - **Site URL**: a URL da Vercel (ex.: `https://central-ggc.vercel.app`); enquanto não houver deploy, `http://localhost:3000`.
   - **Redirect URLs**: adicione `http://localhost:3000/**` e `https://central-ggc.vercel.app/**` (o `**` cobre o link de `nova-senha.html`).
4. Opcional: configure um SMTP próprio em **Authentication > SMTP Settings**. O SMTP padrão do Supabase tem limite baixo de e-mails e pode atrapalhar o "Esqueci a senha".

## Rodar local

Sem build. Sirva a pasta `public/` com o servidor local do repo (Node, sem dependências):

```bash
node serve-local.js
```

Abra `http://localhost:3000`. O servidor escuta só em `127.0.0.1` (nenhuma outra máquina da rede acessa), aceita só GET/HEAD e não sai de `public/`. Não use `npx serve`: ele baixa pacotes do npm a cada execução e por padrão abre a porta para a rede toda.

Nada é carregado de outro site: o `supabase-js` fica em `public/js/vendor/supabase-js-2.45.4.js` (cópia exata do pacote oficial, conferida pelo hash sha384 publicado no jsDelivr) e as fontes em `public/assets/fontes/`, declaradas em `css/fontes.css`. Para trocar a versão do `supabase-js`, baixe o arquivo novo com o número da versão no nome e troque o caminho em todas as páginas. O `index.html` redireciona conforme a sessão: sem login vai para `login.html`; logado (qualquer papel) vai para `menu.html`, o Menu Principal da Central GGC. No menu, o card GGC Awards vai direto para `inicio.html` (votante) ou `admin-menu.html` (admin/dev); o `awards.html` fica só para links antigos. O card Cervejas abre `cervejas.html`, o contador do grupo. O card Bolão abre `futebol.html`, o bolão de futebol. Admin e dev veem ainda, na barra do topo ao lado de Sair, um botão **Participantes** (`admin-contas.html`), o cadastro mestre das contas da Central toda; votante não vê o botão e, se abrir a página, volta para o menu.

**Ver como votante (só dev):** tocando no avatar do topo (ou na foto no canto de cima das telas sem avatar), o dev abre um popup e troca entre a visão completa e a de votante; a troca sempre leva ao menu e, no modo votante, a foto ganha um anel amarelo. É só a tela (`js/auth.js`, guardado no `localStorage` do aparelho e limpo ao Sair): o banco continua tratando a conta como dev, então votos e sugestões feitos nesse modo valem de verdade.

`public/js/config.js` tem a URL e a *publishable key* do projeto. Ela é pública por design (quem protege os dados é o RLS). **A service role key nunca entra no repositório.**

## Fluxo de uso

1. Admin cadastra cada pessoa em **Participantes** (atalho no menu principal) (e-mail, nome, apelido, número, foto, papel) e cria as **Categorias** (uma é a principal).
2. A pessoa abre o site, clica em "Primeiro acesso? Criar conta" e usa o e-mail cadastrado (e-mail fora da lista é recusado).
3. No card **Edição** do menu admin: define o ano e abre a votação. Categorias e números ficam travados.
   - Antes de abrir, escreva o recado do ano em **Boas-vindas**: o votante lê depois de "Começar a votar" e antes da urna (sem texto, a tela é pulada).
4. Cada votante vota uma vez na urna (tudo gravado de uma vez no FIM). A **Apuração** atualiza ao vivo.
5. Admin encerra: o resultado vira snapshot em `edicoes` + `apuracoes` e fica visível **só para admins** (cerimônia).
6. Admin **publica os resultados**: o ano fica visível para todos na tela de resultados e o bastão de admin passa para o vencedor do GGC Of The Year (o admin anterior volta a votante). No GGC Of The Year não podem ser votados o admin do ano e quem venceu nos 3 anos anteriores: o vencedor só volta a concorrer 4 anos depois (venceu em 2026, concorre de novo em 2030). Os vencedores ficam em `vencedores_ggc`, inclusive os anos anteriores ao site. Empate: o dev escolhe o vencedor no card Edição antes de publicar, e depois de publicar a tela de resultados mostra o escolhido como vencedor (selo "Vencedor no desempate").
7. O **novo admin** clica em "Começar novo ano" e escolhe se limpa as categorias (montar do zero) ou mantém para editar. Também dá para limpar pelo botão "Limpar categorias".
8. Votantes veem os resultados pelo link no início; ano com votação em andamento, encerrada ou não publicada fica bloqueado para eles.

## Sugestões de categorias

- Qualquer membro (votante, admin ou dev) manda ideias de categoria pelo botão **Sugerir uma categoria** no início do GGC Awards (`sugestoes.html`), quantas vezes quiser e em qualquer fase da votação.
- Cada envio vira **uma** linha em `sugestoes_categorias`, gravada só pela função `sugerir_categoria()`: o banco passa o texto para MAIÚSCULAS, junta espaços repetidos, limita a 100 caracteres e guarda a conta e o **nome de quem mandou** (copiado na hora, como nas cervejas).
- Todo membro vê **todas** as sugestões em `admin-sugestoes.html`, a mesma tela que o admin abre em **Categorias > Sugestões**. O votante chega pelo botão **Ver sugestões**, no início do Awards e embaixo do formulário de `sugestoes.html`. A lista vem de `listar_sugestoes()`, que devolve só os campos públicos do autor (nome, apelido, número, foto).
- Votante e admin **editam ou excluem só as próprias**; o **dev** edita e exclui qualquer uma (`editar_sugestao()` e `apagar_sugestao()`, mesma normalização do envio; a edição marca `editado_em` e não muda o autor). Na tela, os ícones de lápis e lixeira, o modal de edição e a confirmação de exclusão seguem o padrão de Categorias e Participantes. A tela tem busca e ordem A–Z para achar as repetidas.

## Cervejas

- Cada membro registra as próprias cervejas: o **+** e o **−** só montam a quantidade na tela, e o botão **Confirmar** manda para o banco. Quantidade negativa (tirar) pede confirmação num popup.
- Cada confirmação vira **uma** linha em `cervejas_log` com a quantidade (de −50 a 50, nunca 0), a conta e o **nome de quem registrou**, sempre no ano atual pelo horário de Brasília. Diferente dos votos do Awards, que são anônimos, aqui quem registrou é explícito.
- O log não é editado nem apagado: cerveja registrada a mais se corrige confirmando uma quantidade negativa. Ninguém fica com contagem negativa.
- A tela mostra o total do ano e o ranking por membro; atualiza sozinha quando alguém registra. Logo acima do registrar, **Outros anos** abre, deslizando, uma caneca por ano com o total de cada um (`cervejas_por_ano()`, buscada logo depois do painel para o toque não esperar a rede); tocar numa caneca troca o ano da tela. O botão só aparece quando existe mais de um ano.
- **Cerveja para outra pessoa**: o botão **Outra pessoa** abre a lista de membros e o Confirmar grava na contagem de quem foi escolhido, com o nome dele, como se ele tivesse registrado (`cervejas_adicionar_para()`). Só soma: tirar é só da própria conta.
- **Ranking opcional**: **Sair do ranking** esconde a pessoa do ranking de todo mundo e o ranking dela; **Entrar no ranking** desfaz. Vale para todos os anos. Quem saiu fica em `cervejas_fora_ranking`; a contagem não muda e `cervejas_painel()` continua devolvendo o ranking completo, com `participa` em cada pessoa. Quem esconde é a tela.
- **Atalho do iPhone**: embaixo do ranking, só no iPhone, o botão **Registrar pelo iPhone** (`js/atalho.js`) gera uma chave pessoal para o app Atalhos registrar 1 cerveja por toque, sem abrir o site e sem senha. O atalho faz `POST` em `/rest/v1/rpc/cerveja_pelo_atalho` do Supabase, com o cabeçalho `apikey` (a publishable key) e o corpo `{"p_chave": "..."}`, e mostra o campo `mensagem` da resposta (vêm também `registrada`, `apelido` e `total`).
  - A chave só soma uma cerveja por vez para o dono dela. Cada pessoa tem uma; gerar outra ou desativar derruba a anterior. O banco guarda só o hash, em `cervejas_atalho`.
  - Pedido repetido em menos de 10 segundos não conta (toque duplo, rede que tenta de novo).
  - O atalho é montado à mão pelo passo a passo. O app Atalhos só compartilha por link do iCloud: com um atalho pronto publicado, ponha o link em `LINK_ATALHO` no `js/atalho.js` e o popup troca o passo a passo pelo botão de instalar.
- Anos que começaram fora do site ficam em `cervejas_anos`, com o total contado por fora. Eles mostram o total (fora + site), mas não têm ranking. É o caso de 2026, contado na descrição do grupo do WhatsApp até dezembro. O total de fora é gravado via SQL:

```sql
update public.cervejas_anos set total_externo = 123 where ano = 2026;
```

## Cagômetro

- Contador secreto (`cagometro.html`): não tem botão no menu. Entra quem toca 3 vezes no título **Central GGC**; o menu desce pela descarga em 1,6 s (`js/descarga.js`) enquanto o painel já é buscado.
- Mesma lógica do Cervejômetro (`js/contador.js`), menos lançar para outra pessoa e total contado fora do site. Cada descarga conta 6 litros.
- No banco: `cagadas_log`, `cagadas_fora_ranking`, `registrar_cagada()`, `cagadas_painel()`, `cagadas_por_ano()` e `cagadas_participar()` (`supabase/27_cagometro.sql`). Sair de um ranking não mexe no outro.

## Bolão de futebol

Votação totalmente à parte do Awards: cada membro (votante, admin ou dev) palpita quem vai ser o campeão de cada competição.

- **Competições** (`admin-futebol.html`, só admin e dev, pelo botão **Competições** no topo do bolão): CRUD no mesmo padrão de Categorias (nome, descrição opcional, ordem com subir/descer e o toggle **Entra no bolão**). Nome repetido é recusado. Competição que já tem palpites guardados não pode ser excluída: desative em vez de excluir, e ela sai do bolão sem apagar os anos anteriores.
- **Janela**: o bolão de cada ano fica aberto em **janeiro** (horário de Brasília). Deu fevereiro, fecha sozinho e os palpites do ano ficam guardados, sem edição. Quem decide é o banco (`futebol_aberto()`, que usa `hoje_brasilia()`); a tela só mostra o que o `futebol_painel()` devolve, inclusive os dias que faltam, e o menu sabe se está aberto pelo `menu_painel()`.
- **Palpite**: o nome do time, livre, até 40 caracteres (`futebol_salvar_palpites()` junta espaços repetidos). Pode trocar quantas vezes quiser durante janeiro; apagar o texto apaga o palpite. Um palpite por membro, competição e ano, em `futebol_palpites`, com o **nome de quem palpitou** copiado na hora (como nas cervejas).
- **Segredo**: com o bolão aberto, ninguém vê o palpite dos outros, só **quem já palpitou** e quem falta. Depois que fecha, todo mundo vê tudo, com o placar dos times mais apostados (o mesmo time escrito com acento ou maiúscula diferente conta junto).
- **Telas** (`futebol.html`, uma página só com um switch no topo; o endereço guarda a escolha, `#meus`):
  - **Por competição** (a que abre primeiro): escolhe a competição nos chips de cima, vê o próprio palpite grande no gramado e os palpites de cada membro embaixo.
  - **Meus palpites**: todos os palpites da pessoa de uma vez. Com o bolão aberto vira o formulário: preenche tudo e salva num botão só. Cada item tem **Ver outros**, que leva à competição na outra visão.
  - O seletor de ano mostra os bolões anteriores.

Para testar fora de janeiro, só via SQL e dentro de uma transação desfeita no fim (como no `99_checks.sql`, que troca `futebol_aberto()` e dá rollback).

## Voto secreto: o que o sistema garante e o limite

- `votos` não tem eleitor nem timestamp e usa `id` aleatório; quem votou fica só em `comparecimento`.
- Não existe voto branco nem nulo: `votar()` só aceita número de candidato válido (existe, não é o próprio e, no GGC Of The Year, não é o admin do ano) e recusa o envio inteiro se algum for inválido.
- **Limite:** quem tem acesso de superusuário ao banco, ou um admin que acompanha a apuração ao vivo no instante em que alguém vota, pode inferir um voto por correlação. Para evitar, só consulte a apuração depois de encerrar.

## Publicar

Hospedado na **Vercel** (plano Hobby, gratuito, sem cartão). Site estático, sem build.

1. Em vercel.com, **Add New > Project** e importe este repositório do GitHub.
2. **Framework Preset**: Other. **Root Directory**: `public`.
3. **Build and Output Settings**: deixe os três toggles desligados. Não há build nem install: a Vercel publica a pasta `public/` como está.
4. **Deploy**. Cada push na `main` publica de novo automaticamente.

O `public/vercel.json` define os cabeçalhos de segurança (o site não abre dentro de outro) e o cache: `js/`, `css/` e `assets/` ficam 1 ano no navegador, e as páginas HTML são conferidas a cada visita. Ele fica dentro de `public/` porque a Vercel lê a configuração do Root Directory; na raiz do repositório seria ignorado. Por isso cada arquivo de `js/` e `css/` é carregado com `?v=N`: mudou o arquivo, suba o número em todas as páginas que o carregam.

Depois do primeiro deploy, ajuste **Site URL** e **Redirect URLs** no Supabase (passo 3 acima) com o domínio da Vercel.

## Estrutura

```text
public/    site estático: uma página .html por tela
  js/      base: config, supabase, auth, util, topo, tema, parado, aviso, modal, fundo
           de telas: acesso (login e nova senha), contador (Cervejômetro e Cagômetro), atalho (iPhone),
           cadastro (Categorias e Competições), caneca (menu e Cervejômetro), descarga (menu -> Cagômetro), texto (boas-vindas)
           vendor/ (supabase-js)
  css/     base: tema (cores), fontes, componentes (topo, menu da conta, aviso), membro (telas azuis), admin
           de telas: acesso, contador, atalho, cadastro, caneca
  assets/  imagens e fontes: nada vem de outro site
  vercel.json  cabeçalhos de segurança e cache (fica aqui porque o Root Directory é public)
serve-local.js  servidor local, só para desenvolver
supabase/  SQL numerado + 99_checks.sql; atual/ com o retrato do banco por domínio (só leitura)
```
