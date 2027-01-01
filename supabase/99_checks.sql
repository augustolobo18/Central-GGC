-- GGC Awards — 99: checks (rode DEPOIS de 01-28; nada persiste)
-- Cada bloco falha com ASSERT se algo estiver errado.

-- ------------------------------------------------------------ 1. estaticos
do $$
declare
  v_n int;
  v_cols text[];
begin
  -- RLS ligado nas 8 tabelas
  select count(*) into v_n
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relkind = 'r' and c.relrowsecurity
     and c.relname in ('contas','categorias','eleicao','comparecimento','votos','edicoes','apuracoes','vencedores_ggc');
  assert v_n = 8, format('RLS ligado em %s de 8 tabelas', v_n);

  -- votos: sem eleitor e sem timestamp
  select array_agg(column_name::text order by column_name) into v_cols
    from information_schema.columns where table_schema = 'public' and table_name = 'votos';
  assert v_cols = array['ano','categoria_id','conta_id','id'],
    format('colunas de votos inesperadas: %s', v_cols);
  assert not exists (select 1 from information_schema.columns where table_schema = 'public' and column_name = 'tipo'),
    'a coluna tipo voltou (saiu na 23)';

  -- exatamente uma categoria principal
  select count(*) into v_n from public.categorias where principal;
  assert v_n = 1, format('categorias principais: %s (esperado 1)', v_n);

  -- eleicao com 1 linha (id = 1)
  select count(*) into v_n from public.eleicao;
  assert v_n = 1, 'eleicao deve ter exatamente 1 linha';

  -- conta dev existe (placeholder ou e-mail real)
  assert exists (select 1 from public.contas where role = 'dev'), 'conta dev ausente';

  -- grants de funcoes
  assert not has_function_privilege('anon', 'public.votar(jsonb)', 'execute'), 'anon executa votar';
  assert has_function_privilege('authenticated', 'public.votar(jsonb)', 'execute'), 'authenticated nao executa votar';
  assert not has_function_privilege('anon', 'public.e_admin()', 'execute'), 'anon executa e_admin';
  assert has_function_privilege('supabase_auth_admin', 'public.hook_so_convidados(jsonb)', 'execute'), 'hook sem grant';
  assert not has_function_privilege('authenticated', 'public.hook_so_convidados(jsonb)', 'execute'), 'authenticated executa o hook';
  assert not has_function_privilege('anon', 'public.hook_so_convidados(jsonb)', 'execute'), 'anon executa o hook';
  assert has_table_privilege('supabase_auth_admin', 'public.contas', 'select'), 'supabase_auth_admin sem select em contas';
  assert not has_function_privilege('authenticated', 'public.vencedores_em_carencia()', 'execute'), 'authenticated executa vencedores_em_carencia';
  assert not has_table_privilege('authenticated', 'public.vencedores_ggc', 'insert'), 'authenticated insere em vencedores_ggc';
  assert not has_table_privilege('anon', 'public.vencedores_ggc', 'select'), 'anon le vencedores_ggc';

  -- storage e realtime
  assert exists (select 1 from storage.buckets where id = 'fotos' and public and file_size_limit = 5242880),
    'bucket fotos ausente ou mal configurado';
  select count(*) into v_n from pg_publication_tables
   where pubname = 'supabase_realtime' and schemaname = 'public' and tablename in ('eleicao','comparecimento');
  assert v_n = 2, 'realtime deve publicar eleicao e comparecimento';

  raise notice 'checks estaticos OK';
end $$;

-- ------------------------------------------------ 2. comportamento (rollback)
-- Simula auth com request.jwt.claims + set local role. Tudo roda numa sub-transacao
-- que termina com uma excecao propositada, entao NADA persiste.
-- Pre-requisito: seed aplicado (>= 1 categoria) e votacao em qualquer estado.
do $$
declare
  v_a    uuid := gen_random_uuid();
  v_b    uuid := gen_random_uuid();
  v_adm  uuid := gen_random_uuid();
  v_payload jsonb;
  v_payload_b jsonb;
  v_n    int;
  v_base int;
  v_ok   boolean;
  v_cat  int;
  v_id_a uuid;
  v_id_b uuid;
begin
  begin
    -- ---- setup (como postgres, sem claims)
    select count(*) into v_cat from public.categorias;
    assert v_cat >= 1, 'rode 04_seed.sql antes (>= 1 categoria)';
    assert not exists (select 1 from public.contas where numero in ('91','92')),
      'numeros 91/92 ja usados; o teste precisa deles livres';

    -- ano de teste livre: o ano real da eleição pode já estar encerrado (edicoes) no banco
    assert not exists (select 1 from public.edicoes where ano = 2099), 'ano 2099 já tem edição; o teste precisa dele livre';
    update public.eleicao set status = 'fechada', ano = 2099 where id = 1;
    insert into public.contas (email, nome, apelido, numero, role) values
      ('teste-a@ggc.invalid',   'Teste A',   'A',   '91', 'votante'),
      ('teste-b@ggc.invalid',   'Teste B',   'B',   '92', 'votante'),
      ('teste-adm@ggc.invalid', 'Teste Adm', 'Adm', null, 'admin');
    select id into v_id_a from public.contas where email = 'teste-a@ggc.invalid';
    select id into v_id_b from public.contas where email = 'teste-b@ggc.invalid';

    -- hook
    assert public.hook_so_convidados(jsonb_build_object('user', jsonb_build_object('email', 'Teste-A@GGC.invalid'))) = '{}'::jsonb,
      'hook deveria aceitar e-mail convidado (case-insensitive)';
    assert public.hook_so_convidados(jsonb_build_object('user', jsonb_build_object('email', 'intruso@ggc.invalid')))
             -> 'error' ->> 'http_code' = '403',
      'hook deveria recusar e-mail fora da lista com 403';

    -- trigger ligar_conta
    insert into auth.users (id, email) values
      (v_a, 'teste-a@ggc.invalid'), (v_b, 'teste-b@ggc.invalid'), (v_adm, 'teste-adm@ggc.invalid');
    assert (select user_id from public.contas where email = 'teste-a@ggc.invalid') = v_a, 'ligar_conta nao ligou A';
    assert (select user_id from public.contas where email = 'teste-adm@ggc.invalid') = v_adm, 'ligar_conta nao ligou Adm';

    update public.eleicao set status = 'aberta' where id = 1;

    -- sem branco/nulo: A vota em B (92) em todas; B vota em A (91) em todas
    select jsonb_agg(jsonb_build_object('categoria_id', id, 'numero', '92')) into v_payload from public.categorias;
    select jsonb_agg(jsonb_build_object('categoria_id', id, 'numero', '91')) into v_payload_b from public.categorias;

    select count(*) into v_base from public.votos;

    -- ---- votante A
    perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_a::text, true);
    set local role authenticated;

    assert not public.ja_votei(), 'A ainda nao votou';

    -- urna nao lista o proprio
    assert not exists (select 1 from public.candidatos_urna() where numero = '91'), 'urna lista o proprio eleitor';
    assert exists (select 1 from public.candidatos_urna() where numero = '92'), 'urna deveria listar B';

    -- votante nao encerra nem edita contas
    v_ok := false;
    begin perform public.encerrar_votacao(); exception when others then v_ok := true; end;
    assert v_ok, 'votante conseguiu chamar encerrar_votacao';
    update public.contas set role = 'admin' where user_id = v_a;
    get diagnostics v_n = row_count;
    assert v_n = 0, 'votante conseguiu editar contas';

    -- categoria faltando
    v_ok := false;
    begin perform public.votar(v_payload - 0); exception when others then v_ok := true; end;
    assert v_ok, 'votar aceitou voto sem uma categoria';
    -- proprio numero (91), numero inexistente (93) e branco sao recusados por inteiro
    v_ok := false;
    begin perform public.votar(v_payload_b); exception when others then v_ok := true; end;
    assert v_ok, 'votar aceitou o proprio numero';
    v_ok := false;
    begin perform public.votar((select jsonb_agg(jsonb_build_object('categoria_id', id, 'numero', '93')) from public.categorias)); exception when others then v_ok := true; end;
    assert v_ok, 'votar aceitou numero inexistente';
    v_ok := false;
    begin perform public.votar((select jsonb_agg(jsonb_build_object('categoria_id', id, 'numero', null, 'branco', true)) from public.categorias)); exception when others then v_ok := true; end;
    assert v_ok, 'votar aceitou branco';
    assert not public.ja_votei(), 'voto invalido nao pode registrar comparecimento';

    perform public.votar(v_payload);
    assert public.ja_votei(), 'A deveria constar como votou';

    -- segundo voto bloqueado
    v_ok := false;
    begin perform public.votar(v_payload); exception when others then v_ok := true; end;
    assert v_ok, 'A votou duas vezes';

    -- RLS: votante nao le votos e so ve a propria conta
    select count(*) into v_n from public.votos;
    assert v_n = 0, 'votante enxerga votos';
    select count(*) into v_n from public.contas;
    assert v_n = 1, format('votante enxerga %s contas (esperado 1)', v_n);
    v_ok := false;
    begin perform public.qtd_que_votaram(); exception when others then v_ok := true; end;
    assert v_ok, 'votante chamou qtd_que_votaram';

    -- ---- votante B (vota em A)
    perform set_config('request.jwt.claims', json_build_object('sub', v_b, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_b::text, true);
    perform public.votar(v_payload_b);

    -- ---- admin
    perform set_config('request.jwt.claims', json_build_object('sub', v_adm, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_adm::text, true);

    assert public.e_admin(), 'Adm deveria ser admin';
    assert public.qtd_que_votaram() >= 2, 'qtd_que_votaram deveria contar A e B';

    v_ok := false;
    begin update public.contas set role = 'votante' where role = 'dev'; exception when others then v_ok := true; end;
    assert v_ok, 'admin rebaixou o dev';
    v_ok := false;
    begin insert into public.contas (email, nome, role) values ('outro-dev@ggc.invalid', 'X', 'dev'); exception when others then v_ok := true; end;
    assert v_ok, 'admin criou um dev';
    v_ok := false;
    begin update public.contas set role = 'votante' where user_id = v_adm; exception when others then v_ok := true; end;
    assert v_ok, 'admin mudou o proprio papel';
    v_ok := false;
    begin update public.contas set numero = '93' where id = v_id_a; exception when others then v_ok := true; end;
    assert v_ok, 'numero mudou com a votacao aberta';
    v_ok := false;
    begin perform public.remover_conta(v_id_a); exception when others then v_ok := true; end;
    assert v_ok, 'participante removido com a votacao aberta';
    v_ok := false;
    begin insert into public.categorias (ordem, titulo) values (99, 'Nao pode'); exception when others then v_ok := true; end;
    assert v_ok, 'categoria criada com a votacao aberta';

    -- ---- resultado (como postgres, sem claims)
    reset role;
    perform set_config('request.jwt.claims', '', true);
    perform set_config('request.jwt.claim.sub', '', true);

    select count(*) into v_n from public.votos;
    assert v_n - v_base = 2 * v_cat, format('esperado %s votos novos, vieram %s', 2 * v_cat, v_n - v_base);
    -- cada um recebeu um voto por categoria (o do outro), e so existem votos em candidatos
    assert (select count(*) from public.votos where conta_id = v_id_a) = v_cat, 'A deveria ter um voto por categoria (os de B)';
    assert (select count(*) from public.votos where conta_id = v_id_b) = v_cat, 'B deveria ter um voto por categoria (os de A)';
    assert (select count(*) from public.votos where conta_id is null) = 0, 'voto sem candidato gravado';

    -- encerrar congela (como admin de novo)
    perform set_config('request.jwt.claims', json_build_object('sub', v_adm, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_adm::text, true);
    perform public.encerrar_votacao();
    assert (select status from public.eleicao where id = 1) = 'encerrada', 'status deveria ser encerrada';
    assert exists (select 1 from public.edicoes e where e.ano = (select ano from public.eleicao where id = 1)), 'edicao nao congelada';
    assert exists (select 1 from public.apuracoes a where a.nome = 'Teste A' and a.conta_id = v_id_a),
      'apuracao nao congelou nome e conta';

    -- desfaz tudo
    raise exception '__ggc_rollback__';
  exception
    when raise_exception then
      if sqlerrm <> '__ggc_rollback__' then
        raise;
      end if;
  end;

  reset role;
  raise notice 'checks de comportamento OK (nada persistiu)';
end $$;

-- ------------------------------------------------ 3. elegibilidade do GGC Of The Year (rollback)
-- Quem vence só volta a concorrer 4 anos depois. Usa o ano fictício 2090 para não esbarrar
-- nos vencedores reais; tudo é desfeito no fim.
do $$
declare
  v_a    uuid := gen_random_uuid();
  v_id_b uuid;
  v_id_c uuid;
  v_ok   boolean;
  v_r    record;
begin
  begin
    assert not exists (select 1 from public.contas where numero in ('91','92','93')),
      'numeros 91-93 ja usados; o teste precisa deles livres';

    update public.eleicao set ano = 2090, status = 'aberta' where id = 1;
    insert into public.contas (email, nome, apelido, numero, role) values
      ('teste-a@ggc.invalid', 'Teste A', 'A', '91', 'votante'),
      ('teste-b@ggc.invalid', 'Teste B', 'B', '92', 'votante'),
      ('teste-c@ggc.invalid', 'Teste C', 'C', '93', 'votante');
    select id into v_id_b from public.contas where email = 'teste-b@ggc.invalid';
    select id into v_id_c from public.contas where email = 'teste-c@ggc.invalid';

    -- B venceu no ano anterior, C há 4 anos
    insert into public.vencedores_ggc (ano, conta_id, nome) values (2089, v_id_b, 'Teste B'), (2086, v_id_c, 'Teste C');
    assert v_id_b in (select public.bloqueados_principal()), 'vencedor do ano anterior deveria estar fora';
    assert v_id_c not in (select public.bloqueados_principal()), 'vencedor de 4 anos atras deveria concorrer';
    update public.vencedores_ggc set ano = 2087 where conta_id = v_id_b;
    assert v_id_b in (select public.bloqueados_principal()), 'vencedor de 3 anos atras deveria estar fora';

    -- ano com vencedor registrado nao pode ser reusado (A como admin)
    insert into auth.users (id, email) values (v_a, 'teste-a@ggc.invalid');
    update public.contas set role = 'admin' where email = 'teste-a@ggc.invalid';
    update public.eleicao set status = 'fechada' where id = 1;
    perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_a::text, true);
    set local role authenticated;
    v_ok := false;
    begin perform public.definir_ano(2087); exception when others then v_ok := true; end;
    assert v_ok, 'definir_ano aceitou ano que ja tem vencedor';

    -- A volta a votante e a votacao abre (como postgres, sem claims)
    reset role;
    perform set_config('request.jwt.claims', '', true);
    perform set_config('request.jwt.claim.sub', '', true);
    update public.contas set role = 'votante' where email = 'teste-a@ggc.invalid';
    update public.eleicao set status = 'aberta' where id = 1;

    -- votante A: urna marca B como fora (com o ano), C concorre; votar recusa B no GGC
    perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_a::text, true);
    set local role authenticated;
    select * into v_r from public.candidatos_urna() where numero = '92';
    assert v_r.bloqueado_principal and v_r.venceu_em = 2087, 'urna deveria marcar B como fora (venceu em 2087)';
    select * into v_r from public.candidatos_urna() where numero = '93';
    assert not v_r.bloqueado_principal and v_r.venceu_em is null, 'urna deveria liberar C';
    v_ok := false;
    begin perform public.votar((select jsonb_agg(jsonb_build_object('categoria_id', id, 'numero', '92')) from public.categorias)); exception when others then v_ok := true; end;
    assert v_ok, 'votar aceitou vencedor recente no GGC Of The Year';
    perform public.votar((select jsonb_agg(jsonb_build_object('categoria_id', id, 'numero', '93')) from public.categorias));
    assert public.ja_votei(), 'voto em C deveria valer';

    raise exception '__ggc_rollback__';
  exception
    when raise_exception then
      if sqlerrm <> '__ggc_rollback__' then
        raise;
      end if;
  end;

  reset role;
  raise notice 'checks de elegibilidade OK (nada persistiu)';
end $$;

-- ------------------------------------------------ 4. cervejas (rollback)
-- +/- de dois membros no ano atual, ranking, total de fora do site e bloqueios.
-- Limpa o ano atual só dentro da transação; tudo é desfeito no fim.
do $$
declare
  v_a   uuid := gen_random_uuid();
  v_b   uuid := gen_random_uuid();
  v_ano int  := public.ano_brasilia();
  v_p   jsonb;
  v_ok  boolean;
  v_a_conta uuid;
  v_n   int;
  v_chave text;
  v_velha text;
  v_teste text;
begin
  begin
    insert into public.contas (email, nome, apelido, role) values
      ('teste-cerveja-a@ggc.invalid', 'Teste A', 'A', 'votante'),
      ('teste-cerveja-b@ggc.invalid', 'Teste B', 'B', 'votante');
    insert into auth.users (id, email) values
      (v_a, 'teste-cerveja-a@ggc.invalid'), (v_b, 'teste-cerveja-b@ggc.invalid');
    -- ano atual sem total de fora (ranking ligado) e sem log
    delete from public.cervejas_anos where ano = v_ano;
    delete from public.cervejas_log where ano = v_ano;

    -- membro A
    perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_a::text, true);
    set local role authenticated;

    v_ok := false;
    begin perform public.registrar_cerveja(-1); exception when others then v_ok := true; end;
    assert v_ok, 'registrar_cerveja(-1) aceitou contagem zerada';
    v_ok := false;
    begin perform public.registrar_cerveja(0); exception when others then v_ok := true; end;
    assert v_ok, 'registrar_cerveja aceitou quantidade 0';
    v_ok := false;
    begin perform public.registrar_cerveja(51); exception when others then v_ok := true; end;
    assert v_ok, 'registrar_cerveja aceitou 51 (limite 50)';
    v_ok := false;
    begin insert into public.cervejas_log (conta_id, ano, delta) values (public.minha_conta(), v_ano, 1);
    exception when others then v_ok := true; end;
    assert v_ok, 'authenticated inseriu direto no log';
    v_ok := false;
    begin update public.cervejas_anos set total_externo = 1; exception when others then v_ok := true; end;
    assert v_ok, 'authenticated editou cervejas_anos';

    -- uma confirmação = uma linha com a quantidade
    v_p := public.registrar_cerveja(3);
    assert (v_p->>'meu_total')::int = 3, format('A deveria ter 3: %s', v_p);
    v_ok := false;
    begin perform public.registrar_cerveja(-4); exception when others then v_ok := true; end;
    assert v_ok, 'registrar_cerveja(-4) com 3 deixou a contagem negativa';
    v_p := public.registrar_cerveja(-1);
    assert (v_p->>'meu_total')::int = 2, format('A deveria ter 2 depois de tirar 1: %s', v_p);
    assert (select array_agg(delta order by id) from public.cervejas_log where ano = v_ano) = array[3, -1]::smallint[],
      'log deveria ter 2 linhas: +3 e -1 (uma por confirmação)';
    assert (select count(*) from public.cervejas_log where ano = v_ano and nome = 'Teste A') = 2,
      'log deveria dizer que foi o Teste A (quem registrou é explícito)';

    -- membro B
    perform set_config('request.jwt.claims', json_build_object('sub', v_b, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_b::text, true);
    v_p := public.registrar_cerveja(1);
    assert (v_p->>'total')::int = 3, format('total do ano deveria ser 3: %s', v_p);
    assert (v_p->>'meu_total')::int = 1, 'B deveria ter 1';
    assert (select count(*) from public.cervejas_log where ano = v_ano and nome = 'Teste B') = 1, 'log deveria dizer que foi o Teste B';
    assert (v_p->>'tem_ranking')::boolean, 'ano sem total de fora deveria ter ranking';
    assert jsonb_array_length(v_p->'ranking') = 2, 'ranking deveria ter 2 membros';
    assert v_p->'ranking'->0->>'apelido' = 'A' and (v_p->'ranking'->0->>'posicao')::int = 1, 'A deveria liderar';
    assert (v_p->'ranking'->1->>'eu')::boolean and not (v_p->'ranking'->0->>'eu')::boolean, 'eu deveria marcar só o B';
    assert v_p->'anos' @> to_jsonb(v_ano), 'ano atual deveria estar na lista de anos';

    -- sair do ranking (25): B marca participa = false, mas a contagem e o ranking do banco ficam iguais
    assert (v_p->>'participo')::boolean and not jsonb_path_exists(v_p, '$.ranking[*] ? (@.participa == false)'), 'todo mundo deveria começar no ranking';
    perform public.cervejas_participar(false);
    perform public.cervejas_participar(false);   -- repetir não dá erro
    v_p := public.cervejas_painel(v_ano);
    assert not (v_p->>'participo')::boolean, 'B deveria estar fora do ranking';
    assert (v_p->>'meu_total')::int = 1 and (v_p->>'total')::int = 3 and jsonb_array_length(v_p->'ranking') = 2,
      format('sair do ranking não deveria mudar a contagem: %s', v_p);
    assert (v_p->'ranking'->0->>'participa')::boolean and not (v_p->'ranking'->1->>'participa')::boolean, 'só B deveria estar fora';
    v_ok := false;
    begin delete from public.cervejas_fora_ranking; exception when others then v_ok := true; end;
    assert v_ok, 'authenticated mexeu direto em cervejas_fora_ranking';
    perform public.cervejas_participar(true);
    assert (public.cervejas_painel(v_ano)->>'participo')::boolean, 'B deveria ter voltado ao ranking';

    -- cerveja para outra pessoa (26): B põe 2 para A, no nome de A, e só dá para somar
    v_a_conta := (select (m->>'conta_id')::uuid from jsonb_array_elements(public.cervejas_membros()) m where m->>'nome' = 'Teste A');
    v_p := public.cervejas_adicionar_para(v_a_conta, 2);
    assert (v_p->>'meu_total')::int = 1 and (v_p->>'total')::int = 5, format('as 2 deveriam ir para A: %s', v_p);
    assert (v_p->'ranking'->0->>'total')::int = 4, 'A deveria ter 4';
    assert (select nome from public.cervejas_log where ano = v_ano order by id desc limit 1) = 'Teste A', 'log deveria estar no nome do A';
    foreach v_n in array array[-1, 0, 51] loop
      v_ok := false;
      begin perform public.cervejas_adicionar_para(v_a_conta, v_n); exception when others then v_ok := true; end;
      assert v_ok, format('cervejas_adicionar_para aceitou %s', v_n);
    end loop;
    v_ok := false;
    begin perform public.cervejas_adicionar_para(gen_random_uuid(), 1); exception when others then v_ok := true; end;
    assert v_ok, 'cervejas_adicionar_para aceitou conta que não existe';

    -- atalho do celular (28): a chave do B soma uma por vez, só para ele, sem login
    assert not (public.cervejas_atalho_situacao()->>'ativa')::boolean, 'B ainda não deveria ter chave';
    v_velha := public.cervejas_atalho_gerar();
    v_chave := public.cervejas_atalho_gerar();
    assert (public.cervejas_atalho_situacao()->>'ativa')::boolean, 'B deveria ter chave';
    v_ok := false;
    begin perform 1 from public.cervejas_atalho; exception when insufficient_privilege then v_ok := true; end;
    assert v_ok, 'authenticated leu cervejas_atalho';
    reset role;
    perform set_config('request.jwt.claims', '', true);
    perform set_config('request.jwt.claim.sub', '', true);
    set local role anon;
    foreach v_teste in array array[v_velha, 'ggc_errada', '', null] loop
      v_p := public.cerveja_pelo_atalho(v_teste);
      assert not (v_p->>'registrada')::boolean and not v_p ? 'total', format('chave que não vale passou: %s', v_p);
    end loop;
    v_p := public.cerveja_pelo_atalho(v_chave);
    assert (v_p->>'registrada')::boolean and (v_p->>'total')::int = 2 and v_p->>'apelido' = 'B', format('o atalho deveria somar 1 para B: %s', v_p);
    v_p := public.cerveja_pelo_atalho(v_chave);
    assert not (v_p->>'registrada')::boolean and (v_p->>'total')::int = 2, format('repetição em menos de 10 s contou: %s', v_p);
    reset role;
    assert (select array_agg(nome || delta order by id desc) from (select * from public.cervejas_log where ano = v_ano order by id desc limit 1) l)
      = array['Teste B1'], 'log deveria ter +1 no nome do B';
    update public.cervejas_atalho set usado_em = usado_em - interval '10 seconds';
    set local role anon;
    v_p := public.cerveja_pelo_atalho(v_chave);
    assert (v_p->>'registrada')::boolean and (v_p->>'total')::int = 3, format('depois de 10 s deveria contar: %s', v_p);
    reset role;
    perform set_config('request.jwt.claims', json_build_object('sub', v_b, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_b::text, true);
    set local role authenticated;
    perform public.cervejas_atalho_revogar();
    perform public.registrar_cerveja(-2);   -- volta à conta de antes para os checks abaixo
    reset role;
    set local role anon;
    assert not (public.cerveja_pelo_atalho(v_chave)->>'registrada')::boolean, 'chave desativada ainda registra';

    -- ano que começou fora do site: soma o total de fora e esconde o ranking
    reset role;
    perform set_config('request.jwt.claims', '', true);
    perform set_config('request.jwt.claim.sub', '', true);
    insert into public.cervejas_anos (ano, total_externo) values (v_ano, 100);
    perform set_config('request.jwt.claims', json_build_object('sub', v_b, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_b::text, true);
    set local role authenticated;
    v_p := public.cervejas_painel(v_ano);
    assert (v_p->>'total')::int = 105, format('total deveria somar o de fora (105): %s', v_p);
    assert not (v_p->>'tem_ranking')::boolean and jsonb_array_length(v_p->'ranking') = 0, 'ano de fora nao deveria ter ranking';

    -- canecas "Ano a ano" (24): um item por ano, em ordem, com o mesmo total do painel
    v_p := public.cervejas_por_ano();
    assert (select e->>'total' from jsonb_array_elements(v_p) e where (e->>'ano')::int = v_ano) = '105',
      format('cervejas_por_ano: o ano atual deveria somar o de fora (105): %s', v_p);
    assert not exists (select 1 from jsonb_array_elements(v_p) e
                        where e->'total' is distinct from public.cervejas_painel((e->>'ano')::int)->'total'),
      format('cervejas_por_ano: total diferente do cervejas_painel: %s', v_p);
    assert (select jsonb_agg(e->'ano' order by (e->>'ano')::int desc) from jsonb_array_elements(v_p) e) = public.cervejas_painel(v_ano)->'anos'
       and (select array_agg((e->>'ano')::int order by o) = array_agg((e->>'ano')::int order by (e->>'ano')::int)
              from jsonb_array_elements(v_p) with ordinality x(e, o)),
      format('cervejas_por_ano: anos errados ou fora de ordem: %s', v_p);

    -- ano sem nada
    v_p := public.cervejas_painel(2090);
    assert (v_p->>'total')::int = 0 and (v_p->>'meu_total')::int = 0 and (v_p->>'tem_ranking')::boolean, 'ano vazio deveria zerar';

    raise exception '__ggc_rollback__';
  exception
    when raise_exception then
      if sqlerrm <> '__ggc_rollback__' then
        raise;
      end if;
  end;

  reset role;
  raise notice 'checks de cervejas OK (nada persistiu)';
end $$;

-- sem sessão (anon) nada de cervejas
do $$
begin
  assert not has_function_privilege('anon', 'public.registrar_cerveja(int)', 'execute'), 'anon executa registrar_cerveja';
  assert not has_function_privilege('anon', 'public.cervejas_painel(int)', 'execute'), 'anon executa cervejas_painel';
  assert not has_function_privilege('anon', 'public.cervejas_por_ano()', 'execute'), 'anon executa cervejas_por_ano';
  assert not has_function_privilege('anon', 'public.cervejas_participar(boolean)', 'execute'), 'anon executa cervejas_participar';
  assert not has_function_privilege('anon', 'public.cervejas_membros()', 'execute'), 'anon executa cervejas_membros';
  assert not has_function_privilege('anon', 'public.cervejas_adicionar_para(uuid, int)', 'execute'), 'anon executa cervejas_adicionar_para';
  assert not has_table_privilege('anon', 'public.cervejas_fora_ranking', 'select'), 'anon le cervejas_fora_ranking';
  assert not has_function_privilege('authenticated', 'public.ano_brasilia()', 'execute'), 'authenticated executa ano_brasilia';
  assert not has_table_privilege('anon', 'public.cervejas_log', 'select'), 'anon le cervejas_log';
  -- atalho do celular: sem login só dá para registrar com a chave
  assert has_function_privilege('anon', 'public.cerveja_pelo_atalho(text)', 'execute'), 'anon não executa cerveja_pelo_atalho';
  assert not has_function_privilege('anon', 'public.cervejas_atalho_gerar()', 'execute'), 'anon executa cervejas_atalho_gerar';
  assert not has_function_privilege('anon', 'public.cervejas_atalho_revogar()', 'execute'), 'anon executa cervejas_atalho_revogar';
  assert not has_function_privilege('anon', 'public.cervejas_atalho_situacao()', 'execute'), 'anon executa cervejas_atalho_situacao';
  assert not has_table_privilege('anon', 'public.cervejas_atalho', 'select'), 'anon le cervejas_atalho';
end $$;

-- ------------------------------------------------ 4b. Cagômetro (rollback)
-- mesma lógica das cervejas: +/- de dois membros, ranking opcional, ano a ano e bloqueios
do $$
declare
  v_a   uuid := gen_random_uuid();
  v_b   uuid := gen_random_uuid();
  v_ano int  := public.ano_brasilia();
  v_p   jsonb;
  v_ok  boolean;
  v_n   int;
begin
  begin
    insert into public.contas (email, nome, apelido, role) values
      ('teste-cagada-a@ggc.invalid', 'Teste A', 'A', 'votante'),
      ('teste-cagada-b@ggc.invalid', 'Teste B', 'B', 'votante');
    insert into auth.users (id, email) values
      (v_a, 'teste-cagada-a@ggc.invalid'), (v_b, 'teste-cagada-b@ggc.invalid');
    delete from public.cagadas_log;
    insert into public.cagadas_log (nome, ano, delta) values ('Antigo', v_ano - 1, 7);

    -- membro A
    perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_a::text, true);
    set local role authenticated;
    foreach v_n in array array[-1, 0, 51] loop
      v_ok := false;
      begin perform public.registrar_cagada(v_n); exception when others then v_ok := true; end;
      assert v_ok, format('registrar_cagada aceitou %s com a contagem zerada', v_n);
    end loop;
    v_ok := false;
    begin insert into public.cagadas_log (nome, ano, delta) values ('x', v_ano, 1);
    exception when insufficient_privilege then v_ok := true; end;
    assert v_ok, 'authenticated inseriu direto no cagadas_log';
    perform public.registrar_cagada(3);
    v_ok := false;
    begin perform public.registrar_cagada(-4); exception when others then v_ok := true; end;
    assert v_ok, 'registrar_cagada(-4) com 3 deixou a contagem negativa';
    v_p := public.registrar_cagada(-1);
    assert (v_p->>'meu_total')::int = 2, format('A deveria ter 2: %s', v_p);
    assert (select array_agg(delta order by id) from public.cagadas_log where ano = v_ano and nome = 'Teste A') = array[3, -1]::smallint[],
      'cagadas_log deveria ter +3 e -1 no nome do Teste A';

    -- membro B
    perform set_config('request.jwt.claims', json_build_object('sub', v_b, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_b::text, true);
    v_p := public.registrar_cagada(1);
    assert (v_p->>'total')::int = 3 and (v_p->>'meu_total')::int = 1, format('total 3 e B com 1: %s', v_p);
    assert v_p->'ranking'->0->>'apelido' = 'A' and (v_p->'ranking'->1->>'eu')::boolean, 'A deveria liderar e eu marcar só o B';
    assert v_p->'anos' = jsonb_build_array(v_ano, v_ano - 1), format('anos errados: %s', v_p->'anos');
    assert public.cagadas_por_ano() = jsonb_build_array(
             jsonb_build_object('ano', v_ano - 1, 'total', 7), jsonb_build_object('ano', v_ano, 'total', 3)),
      format('cagadas_por_ano errado: %s', public.cagadas_por_ano());

    -- sair do ranking não muda a contagem nem o ranking das cervejas
    perform public.cagadas_participar(false);
    perform public.cagadas_participar(false);   -- repetir não dá erro
    v_p := public.cagadas_painel(null);
    assert not (v_p->>'participo')::boolean and (v_p->>'total')::int = 3 and jsonb_array_length(v_p->'ranking') = 2
       and (v_p->'ranking'->0->>'participa')::boolean and not (v_p->'ranking'->1->>'participa')::boolean,
      format('só B deveria estar fora, com a contagem igual: %s', v_p);
    assert (public.cervejas_painel(null)->>'participo')::boolean, 'sair do Cagômetro tirou do ranking de cervejas';
    v_ok := false;
    begin delete from public.cagadas_fora_ranking; exception when insufficient_privilege then v_ok := true; end;
    assert v_ok, 'authenticated mexeu direto em cagadas_fora_ranking';
    perform public.cagadas_participar(true);
    assert (public.cagadas_painel(null)->>'participo')::boolean, 'B deveria ter voltado ao ranking';

    raise exception '__ggc_rollback__';
  exception
    when raise_exception then
      if sqlerrm <> '__ggc_rollback__' then
        raise;
      end if;
  end;

  reset role;
  raise notice 'checks do Cagômetro OK (nada persistiu)';
end $$;

do $$
declare
  f text;
begin
  foreach f in array array['public.cagadas_painel(int)', 'public.registrar_cagada(int)', 'public.cagadas_por_ano()', 'public.cagadas_participar(boolean)'] loop
    assert not has_function_privilege('anon', f, 'execute'), format('anon executa %s', f);
  end loop;
  assert not has_table_privilege('anon', 'public.cagadas_log', 'select'), 'anon le cagadas_log';
  assert not has_table_privilege('anon', 'public.cagadas_fora_ranking', 'select'), 'anon le cagadas_fora_ranking';
end $$;

-- ------------------------------------------------ 5. sugestões de categorias (rollback)
-- Envio normaliza para maiúsculas, guarda quem mandou, aceita repetidas e cada um só vê as próprias.
do $$
declare
  v_a  uuid := gen_random_uuid();
  v_b  uuid := gen_random_uuid();
  v_r  jsonb;
  v_n  int;
  v_ok boolean;
begin
  begin
    insert into public.contas (email, nome, apelido, role) values
      ('teste-sugestao-a@ggc.invalid', 'Teste A', 'A', 'votante'),
      ('teste-sugestao-b@ggc.invalid', 'Teste B', 'B', 'votante');
    insert into auth.users (id, email) values
      (v_a, 'teste-sugestao-a@ggc.invalid'), (v_b, 'teste-sugestao-b@ggc.invalid');

    -- membro A
    perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_a::text, true);
    set local role authenticated;

    v_r := public.sugerir_categoria(E'  melhor   ação\n de domingo ');
    assert v_r->>'texto' = 'MELHOR AÇÃO DE DOMINGO', format('sugestão deveria virar maiúscula e sem espaço sobrando: %s', v_r);
    v_r := public.sugerir_categoria('melhor ação de domingo');
    select count(*) into v_n from public.sugestoes_categorias where texto = 'MELHOR AÇÃO DE DOMINGO';
    assert v_n = 2, format('a mesma sugestão mandada 2 vezes deveria virar 2 linhas, veio %s', v_n);
    assert (select count(*) from public.sugestoes_categorias where nome = 'Teste A') = 2, 'sugestão deveria dizer que foi o Teste A';

    v_ok := false;
    begin perform public.sugerir_categoria('   '); exception when others then v_ok := true; end;
    assert v_ok, 'sugerir_categoria aceitou texto vazio';
    v_ok := false;
    begin perform public.sugerir_categoria(repeat('a', 101)); exception when others then v_ok := true; end;
    assert v_ok, 'sugerir_categoria aceitou mais de 100 caracteres';
    v_ok := false;
    begin insert into public.sugestoes_categorias (conta_id, nome, texto) values (public.minha_conta(), 'Teste A', 'DIRETO');
    exception when others then v_ok := true; end;
    assert v_ok, 'authenticated inseriu direto em sugestoes_categorias';
    v_ok := false;
    begin update public.sugestoes_categorias set texto = 'OUTRA'; v_ok := not found;
    exception when others then v_ok := true; end;
    assert v_ok, 'authenticated editou sugestoes_categorias';

    -- membro B: não vê as do A
    perform set_config('request.jwt.claims', json_build_object('sub', v_b, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_b::text, true);
    perform public.sugerir_categoria('pior motorista');
    select count(*) into v_n from public.sugestoes_categorias;
    assert v_n = 1, format('B deveria ver só a própria sugestão, viu %s', v_n);

    raise exception '__ggc_rollback__';
  exception
    when raise_exception then
      if sqlerrm <> '__ggc_rollback__' then
        raise;
      end if;
  end;

  reset role;
  raise notice 'checks de sugestões OK (nada persistiu)';
end $$;

do $$
begin
  assert not has_function_privilege('anon', 'public.sugerir_categoria(text)', 'execute'), 'anon executa sugerir_categoria';
  assert has_function_privilege('authenticated', 'public.sugerir_categoria(text)', 'execute'), 'authenticated nao executa sugerir_categoria';
  assert not has_table_privilege('anon', 'public.sugestoes_categorias', 'select'), 'anon le sugestoes_categorias';
end $$;

-- ------------------------------------------------ 6. sugestões visíveis e CRUD das próprias (rollback)
-- Todos veem todas pela listar_sugestoes(); votante e admin editam e apagam só as próprias; dev, todas.
do $$
declare
  v_a   uuid := gen_random_uuid();
  v_b   uuid := gen_random_uuid();
  v_adm uuid := gen_random_uuid();
  v_dev uuid := gen_random_uuid();
  v_ida bigint;
  v_idc bigint;
  v_idb bigint;
  v_r   jsonb;
  v_n   int;
  v_ok  boolean;
begin
  begin
    insert into public.contas (email, nome, apelido, role) values
      ('teste-sug2-a@ggc.invalid', 'Teste A', 'A', 'votante'),
      ('teste-sug2-b@ggc.invalid', 'Teste B', 'B', 'votante'),
      ('teste-sug2-adm@ggc.invalid', 'Teste Adm', 'Adm', 'admin'),
      ('teste-sug2-dev@ggc.invalid', 'Teste Dev', 'Dev', 'dev');
    insert into auth.users (id, email) values
      (v_a, 'teste-sug2-a@ggc.invalid'), (v_b, 'teste-sug2-b@ggc.invalid'), (v_adm, 'teste-sug2-adm@ggc.invalid'),
      (v_dev, 'teste-sug2-dev@ggc.invalid');

    set local role authenticated;

    -- A e B mandam uma cada
    perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_a::text, true);
    v_ida := (public.sugerir_categoria('ideia do a')->>'id')::bigint;
    v_idc := (public.sugerir_categoria('outra do a')->>'id')::bigint;
    perform set_config('request.jwt.claims', json_build_object('sub', v_b, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_b::text, true);
    v_idb := (public.sugerir_categoria('ideia do b')->>'id')::bigint;

    -- B vê as duas, com autor, e só a dele marcada como minha
    select count(*) into v_n from public.listar_sugestoes() where id in (v_ida, v_idb);
    assert v_n = 2, format('B deveria ver as 2 sugestões na lista, viu %s', v_n);
    assert not (select pode_mexer from public.listar_sugestoes() where id = v_ida), 'B não deveria poder mexer na do A';
    assert (select pode_mexer from public.listar_sugestoes() where id = v_idb), 'B deveria poder mexer na própria';
    assert (select minha from public.listar_sugestoes() where id = v_idb), 'a do B deveria vir como minha';
    assert not (select minha from public.listar_sugestoes() where id = v_ida), 'a do A não deveria vir como minha para o B';
    assert (select nome from public.listar_sugestoes() where id = v_ida) = 'Teste A', 'lista deveria dizer que foi o Teste A';

    -- B edita a própria (normaliza) e não mexe na do A
    v_r := public.editar_sugestao(v_idb, '  ideia   NOVA do b ');
    assert v_r->>'texto' = 'IDEIA NOVA DO B', format('edição deveria normalizar: %s', v_r);
    assert (select editado_em is not null from public.listar_sugestoes() where id = v_idb), 'edição deveria marcar editado_em';
    v_ok := false;
    begin perform public.editar_sugestao(v_ida, 'hack'); exception when others then v_ok := true; end;
    assert v_ok, 'B editou a sugestão do A';
    v_ok := false;
    begin perform public.editar_sugestao(v_idb, '   '); exception when others then v_ok := true; end;
    assert v_ok, 'editar_sugestao aceitou texto vazio';
    v_ok := false;
    begin perform public.apagar_sugestao(v_ida); exception when others then v_ok := true; end;
    assert v_ok, 'B apagou a sugestão do A';

    -- admin também não mexe na dos outros
    perform set_config('request.jwt.claims', json_build_object('sub', v_adm, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_adm::text, true);
    v_ok := false;
    begin perform public.apagar_sugestao(v_ida); exception when others then v_ok := true; end;
    assert v_ok, 'admin apagou a sugestão do A';
    v_ok := false;
    begin perform public.editar_sugestao(v_ida, 'hack'); exception when others then v_ok := true; end;
    assert v_ok, 'admin editou a sugestão do A';
    assert not (select pode_mexer from public.listar_sugestoes() where id = v_ida), 'admin não deveria poder mexer na do A';

    -- dev mexe em qualquer uma
    perform set_config('request.jwt.claims', json_build_object('sub', v_dev, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_dev::text, true);
    assert (select pode_mexer from public.listar_sugestoes() where id = v_ida), 'dev deveria poder mexer na do A';
    v_r := public.editar_sugestao(v_idc, 'corrigida pelo dev');
    assert v_r->>'texto' = 'CORRIGIDA PELO DEV', format('dev deveria editar a do A: %s', v_r);
    assert (select nome from public.listar_sugestoes() where id = v_idc) = 'Teste A', 'edição do dev não muda o autor';
    perform public.apagar_sugestao(v_idc);
    assert not exists (select 1 from public.listar_sugestoes() where id = v_idc), 'dev deveria apagar a do A';

    -- A apaga a própria
    perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_a::text, true);
    perform public.apagar_sugestao(v_ida);
    assert not exists (select 1 from public.listar_sugestoes() where id = v_ida), 'sugestão do A deveria ter sido apagada';
    assert (select texto from public.listar_sugestoes() where id = v_idb) = 'IDEIA NOVA DO B', 'sugestão do B deveria continuar';

    raise exception '__ggc_rollback__';
  exception
    when raise_exception then
      if sqlerrm <> '__ggc_rollback__' then
        raise;
      end if;
  end;

  reset role;
  raise notice 'checks de sugestões visíveis OK (nada persistiu)';
end $$;

do $$
begin
  assert not has_function_privilege('anon', 'public.listar_sugestoes()', 'execute'), 'anon executa listar_sugestoes';
  assert not has_function_privilege('anon', 'public.editar_sugestao(bigint, text)', 'execute'), 'anon executa editar_sugestao';
  assert not has_function_privilege('anon', 'public.apagar_sugestao(bigint)', 'execute'), 'anon executa apagar_sugestao';
  assert not has_function_privilege('authenticated', 'public.normalizar_sugestao(text)', 'execute'), 'authenticated executa normalizar_sugestao';
end $$;

-- ------------------------------------------------ 7. bolão de futebol (rollback)
-- CRUD de competições só para admin, janela de janeiro, palpite secreto enquanto aberto,
-- tudo visível depois de fechar. A janela é forçada (aberta/fechada) trocando
-- futebol_aberto() dentro da transação; tudo é desfeito no fim.
do $$
declare
  v_a    uuid := gen_random_uuid();
  v_b    uuid := gen_random_uuid();
  v_adm  uuid := gen_random_uuid();
  v_ano  int  := public.ano_brasilia();
  v_c1   bigint;
  v_c2   bigint;
  v_p    jsonb;
  v_n    int;
  v_ok   boolean;
begin
  begin
    insert into public.contas (email, nome, apelido, role) values
      ('teste-fut-a@ggc.invalid', 'Teste A', 'A', 'votante'),
      ('teste-fut-b@ggc.invalid', 'Teste B', 'B', 'votante'),
      ('teste-fut-adm@ggc.invalid', 'Teste Adm', 'Adm', 'admin');
    insert into auth.users (id, email) values
      (v_a, 'teste-fut-a@ggc.invalid'), (v_b, 'teste-fut-b@ggc.invalid'), (v_adm, 'teste-fut-adm@ggc.invalid');
    delete from public.futebol_palpites where ano = v_ano;

    -- bolão aberto
    create or replace function public.futebol_aberto()
    returns boolean language sql stable set search_path = '' as $f$ select true $f$;

    -- votante não mexe nas competições
    perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_a::text, true);
    set local role authenticated;
    v_ok := false;
    begin insert into public.futebol_competicoes (nome) values ('Hack'); exception when others then v_ok := true; end;
    assert v_ok, 'votante criou competição';

    -- admin cria (nome repetido é recusado)
    perform set_config('request.jwt.claims', json_build_object('sub', v_adm, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_adm::text, true);
    insert into public.futebol_competicoes (ordem, nome) values (901, 'Teste Liga Um') returning id into v_c1;
    insert into public.futebol_competicoes (ordem, nome) values (902, 'Teste Liga Dois') returning id into v_c2;
    v_ok := false;
    begin insert into public.futebol_competicoes (nome) values ('  teste liga um '); exception when others then v_ok := true; end;
    assert v_ok, 'aceitou competição com nome repetido';

    -- A palpita; B vê que A palpitou, mas não em quem
    perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_a::text, true);
    v_ok := false;
    begin insert into public.futebol_palpites (ano, competicao_id, conta_id, nome, campeao)
          values (v_ano, v_c1, public.minha_conta(), 'x', 'x');
    exception when others then v_ok := true; end;
    assert v_ok, 'authenticated inseriu palpite direto na tabela';
    v_p := public.futebol_salvar_palpites(jsonb_build_array(
      jsonb_build_object('competicao_id', v_c1, 'campeao', '  Time   do A '),
      jsonb_build_object('competicao_id', v_c2, 'campeao', 'Outro')));
    assert (v_p->>'secreto')::boolean and (v_p->>'ano')::int = v_ano, format('painel aberto inesperado: %s', v_p);
    assert (select campeao from public.futebol_palpites where competicao_id = v_c1 and conta_id = public.minha_conta()) = 'Time do A',
      'campeão deveria ter os espaços normalizados';
    assert (select nome from public.futebol_palpites where competicao_id = v_c1 and conta_id = public.minha_conta()) = 'Teste A',
      'palpite deveria guardar quem palpitou';
    -- campeão vazio apaga
    perform public.futebol_salvar_palpites(jsonb_build_array(jsonb_build_object('competicao_id', v_c2, 'campeao', ' ')));
    assert not exists (select 1 from public.futebol_palpites where competicao_id = v_c2), 'campeão vazio deveria apagar o palpite';
    v_ok := false;
    begin perform public.futebol_salvar_palpites(jsonb_build_array(jsonb_build_object('competicao_id', v_c1, 'campeao', repeat('x', 41))));
    exception when others then v_ok := true; end;
    assert v_ok, 'aceitou campeão com mais de 40 caracteres';
    v_ok := false;
    begin perform public.futebol_salvar_palpites(jsonb_build_array(jsonb_build_object('competicao_id', -1, 'campeao', 'x')));
    exception when others then v_ok := true; end;
    assert v_ok, 'aceitou competição inexistente';

    perform set_config('request.jwt.claims', json_build_object('sub', v_b, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_b::text, true);
    v_p := public.futebol_painel();
    select count(*) into v_n from jsonb_array_elements(v_p->'palpites') e
     where (e->>'competicao_id')::bigint = v_c1 and e->>'nome' = 'Teste A';
    assert v_n = 1, 'B deveria ver que A palpitou';
    assert not exists (select 1 from jsonb_array_elements(v_p->'palpites') e
                        where (e->>'competicao_id')::bigint = v_c1 and e->>'campeao' is not null),
      'B viu o palpite do A com o bolão aberto';
    assert not exists (select 1 from public.futebol_palpites where competicao_id = v_c1), 'B leu palpite do A direto na tabela';
    assert exists (select 1 from jsonb_array_elements(v_p->'membros') e where e->>'nome' = 'Teste B' and (e->>'eu')::boolean),
      'com o bolão aberto, todos os membros aparecem (inclusive quem não palpitou)';
    perform public.futebol_salvar_palpites(jsonb_build_array(jsonb_build_object('competicao_id', v_c1, 'campeao', 'Time do B')));

    -- competição com palpite não se apaga; desativada sai do bolão aberto
    perform set_config('request.jwt.claims', json_build_object('sub', v_adm, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_adm::text, true);
    v_ok := false;
    begin delete from public.futebol_competicoes where id = v_c1; exception when others then v_ok := true; end;
    assert v_ok, 'apagou competição que já tem palpites';
    delete from public.futebol_competicoes where id = v_c2;
    assert not exists (select 1 from public.futebol_competicoes where id = v_c2), 'competição sem palpites deveria ser apagada';
    insert into public.futebol_competicoes (ordem, nome, ativa) values (903, 'Teste Liga Off', false) returning id into v_c2;
    v_p := public.futebol_painel();
    assert not exists (select 1 from jsonb_array_elements(v_p->'competicoes') e where (e->>'id')::bigint = v_c2),
      'competição desativada não deveria aparecer no bolão aberto';
    v_ok := false;
    begin perform public.futebol_salvar_palpites(jsonb_build_array(jsonb_build_object('competicao_id', v_c2, 'campeao', 'x')));
    exception when others then v_ok := true; end;
    assert v_ok, 'aceitou palpite em competição desativada';

    -- bolão fechado: ninguém palpita, todo mundo vê tudo
    reset role;
    create or replace function public.futebol_aberto()
    returns boolean language sql stable set search_path = '' as $f$ select false $f$;
    perform set_config('request.jwt.claims', json_build_object('sub', v_b, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_b::text, true);
    set local role authenticated;
    v_ok := false;
    begin perform public.futebol_salvar_palpites(jsonb_build_array(jsonb_build_object('competicao_id', v_c1, 'campeao', 'Outro')));
    exception when others then v_ok := true; end;
    assert v_ok, 'aceitou palpite com o bolão fechado';
    v_p := public.futebol_painel(v_ano);
    assert not (v_p->>'secreto')::boolean, 'bolão fechado não deveria ser secreto';
    assert exists (select 1 from jsonb_array_elements(v_p->'palpites') e
                    where (e->>'competicao_id')::bigint = v_c1 and e->>'campeao' = 'Time do A'),
      'com o bolão fechado, B deveria ver o palpite do A';
    assert exists (select 1 from jsonb_array_elements(v_p->'competicoes') e where (e->>'id')::bigint = v_c1),
      'competição com palpites deveria aparecer no ano fechado';
    assert not exists (select 1 from jsonb_array_elements(v_p->'membros') e where e->>'nome' = 'Teste Adm'),
      'no ano fechado, só quem palpitou aparece';
    assert v_p->'anos' @> to_jsonb(v_ano), 'ano atual deveria estar na lista de anos';

    raise exception '__ggc_rollback__';
  exception
    when raise_exception then
      if sqlerrm <> '__ggc_rollback__' then
        raise;
      end if;
  end;

  reset role;
  raise notice 'checks do bolão de futebol OK (nada persistiu)';
end $$;

do $$
begin
  assert not has_function_privilege('anon', 'public.futebol_painel(int)', 'execute'), 'anon executa futebol_painel';
  assert not has_function_privilege('anon', 'public.futebol_salvar_palpites(jsonb)', 'execute'), 'anon executa futebol_salvar_palpites';
  assert not has_function_privilege('authenticated', 'public.futebol_aberto()', 'execute'), 'authenticated executa futebol_aberto';
  assert not has_table_privilege('anon', 'public.futebol_palpites', 'select'), 'anon le futebol_palpites';
  assert not has_table_privilege('authenticated', 'public.futebol_palpites', 'insert'), 'authenticated insere em futebol_palpites';
  -- a troca de futebol_aberto() dos checks foi desfeita
  assert public.futebol_aberto() = (extract(month from now() at time zone 'America/Sao_Paulo')::int = 1), 'futebol_aberto() ficou alterada';
end $$;

-- ------------------------------------------------ 8. painel de resultados (rollback)
-- apuracao_painel(): quem vê qual ano, ao vivo só para admin, visão de votante do dev e foto do cadastro.
-- Anos fictícios: 2097 publicado, 2098 encerrado sem publicar, 2099 o atual. Tudo é desfeito no fim.
do $$
declare
  v_a    uuid := gen_random_uuid();
  v_adm  uuid := gen_random_uuid();
  v_sem  uuid := gen_random_uuid();
  v_id_a uuid;
  v_cat  uuid;
  v_p    jsonb;
  v_ok   boolean;
begin
  begin
    assert not exists (select 1 from public.edicoes where ano between 2097 and 2099),
      'anos 2097-2099 já têm edição; o teste precisa deles livres';
    assert not exists (select 1 from public.contas where numero = '91'), 'numero 91 ja usado; o teste precisa dele livre';

    update public.eleicao set ano = 2099, status = 'aberta' where id = 1;
    insert into public.contas (email, nome, apelido, numero, role, foto_url) values
      ('teste-a@ggc.invalid',   'Teste A',   'A',   '91', 'votante', 'https://teste.invalid/contas/a-mini.webp'),
      ('teste-adm@ggc.invalid', 'Teste Adm', 'Adm', null, 'admin',   null);
    -- v_sem entra no auth sem conta no GGC
    insert into auth.users (id, email) values
      (v_a, 'teste-a@ggc.invalid'), (v_adm, 'teste-adm@ggc.invalid'), (v_sem, 'teste-sem@ggc.invalid');
    select id into v_id_a from public.contas where email = 'teste-a@ggc.invalid';
    select id into v_cat from public.categorias where principal;

    -- 2099 ao vivo: 2 votos em A na principal, 1 comparecimento
    insert into public.votos (ano, categoria_id, conta_id) values
      (2099, v_cat, v_id_a), (2099, v_cat, v_id_a);
    insert into public.comparecimento (ano, user_id) values (2099, v_a);
    insert into public.edicoes (ano, eleitores, votaram, publicada_em) values (2097, 10, 9, now()), (2098, 11, 8, null);
    -- 2098 sem conta_id: como se a conta tivesse sido removida depois
    insert into public.apuracoes (ano, categoria_ordem, categoria_titulo, principal, numero, nome, conta_id, votos) values
      (2097, 1, 'Categoria 2097', true, '91', 'Teste A', v_id_a, 5),
      (2098, 1, 'Categoria 2098', true, '91', 'Teste A', null,   7);
    insert into public.vencedores_ggc (ano, conta_id, nome) values (2097, v_id_a, 'Teste A');

    -- ---- votante A, votação aberta: cai no último ano publicado
    perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_a::text, true);
    set local role authenticated;
    v_p := public.apuracao_painel();
    assert v_p->>'modo' = 'congelado' and (v_p->>'ano_sel')::int = 2097,
      format('votante com a votação aberta deveria cair em 2097: %s', v_p->>'modo');
    assert v_p->>'vencedor' = 'Teste A' and jsonb_array_length(v_p->'linhas') = 1
       and (v_p->>'votaram')::int = 9 and v_p->>'publicada_em' is not null, 'dados de 2097 incompletos';
    assert v_p->'linhas'->0->>'foto_url' = 'https://teste.invalid/contas/a-mini.webp',
      'a foto do resultado congelado deveria vir do cadastro';
    assert not (v_p->'anos' @> '[2098]' or v_p->'anos' @> '[2099]'), 'votante vê ano não publicado na lista';
    v_p := public.apuracao_painel(2098);
    assert (v_p->>'ano_sel')::int = 2097, 'votante abriu a edição 2098, que não foi publicada';
    v_p := public.apuracao_painel(2099, false);
    assert v_p->>'modo' <> 'ao_vivo' and (v_p->>'ano_sel')::int = 2097, 'votante viu a apuração ao vivo';

    -- ---- admin: ao vivo, edição não publicada e visão de votante
    perform set_config('request.jwt.claims', json_build_object('sub', v_adm, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_adm::text, true);
    v_p := public.apuracao_painel();
    assert v_p->>'modo' = 'ao_vivo' and v_p->>'ano_sel' is null and (v_p->>'ano')::int = 2099,
      format('admin deveria ver 2099 ao vivo: %s', v_p->>'modo');
    assert (v_p->>'votaram')::int = 1, 'ao vivo: deveria contar 1 que votou';
    assert exists (select 1 from jsonb_array_elements(v_p->'linhas') e
                    where (e->>'categoria_id')::uuid = v_cat and (e->>'conta_id')::uuid = v_id_a
                      and (e->>'votos')::int = 2 and e->>'nome' = 'Teste A'),
      'ao vivo sem os 2 votos de A na principal';
    assert jsonb_array_length(v_p->'categorias') = (select count(*) from public.categorias), 'ao vivo sem todas as categorias';
    v_p := public.apuracao_painel(2098);
    assert v_p->>'modo' = 'congelado' and (v_p->>'ano_sel')::int = 2098 and v_p->>'publicada_em' is null
       and (v_p->'linhas'->0->>'votos')::int = 7, 'admin deveria ver 2098 encerrado sem publicar';
    assert v_p->'linhas'->0->>'foto_url' is null and v_p->'linhas'->0->>'nome' = 'Teste A',
      'conta removida: nome do ano e sem foto';
    v_p := public.apuracao_painel(null, true);
    assert (v_p->>'ano_sel')::int = 2097 and not v_p->'anos' @> '[2098]', 'visão de votante deveria responder como votante';

    -- ---- votação fechada: aviso para o admin
    reset role;
    update public.eleicao set status = 'fechada' where id = 1;
    set local role authenticated;
    v_p := public.apuracao_painel();
    assert v_p->>'modo' = 'fechada' and (v_p->>'ano')::int = 2099, 'votação fechada deveria dar o modo fechada';

    -- ---- 2099 encerrado: admin vê o congelado; votante continua sem ver até publicar
    reset role;
    insert into public.edicoes (ano, eleitores, votaram) values (2099, 2, 1);
    update public.eleicao set status = 'encerrada' where id = 1;
    set local role authenticated;
    v_p := public.apuracao_painel();
    assert v_p->>'modo' = 'congelado' and (v_p->>'ano')::int = 2099 and v_p->>'ano_sel' is null,
      'admin com o ano atual encerrado deveria ver o resultado congelado';
    perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_a::text, true);
    v_p := public.apuracao_painel();
    assert (v_p->>'ano_sel')::int = 2097, 'votante viu 2099 encerrado antes de publicar';

    -- ---- 2099 publicado: votante vê o ano atual
    reset role;
    update public.edicoes set publicada_em = now() where ano = 2099;
    update public.eleicao set status = 'publicada' where id = 1;
    set local role authenticated;
    v_p := public.apuracao_painel();
    assert v_p->>'modo' = 'congelado' and (v_p->>'ano')::int = 2099 and v_p->>'ano_sel' is null,
      'votante deveria ver o ano atual depois de publicado';

    -- ---- sem conta no GGC: recusa
    perform set_config('request.jwt.claims', json_build_object('sub', v_sem, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_sem::text, true);
    v_ok := false;
    begin perform public.apuracao_painel(); exception when insufficient_privilege then v_ok := true; end;
    assert v_ok, 'apuracao_painel respondeu para quem não tem conta no GGC';

    raise exception '__ggc_rollback__';
  exception
    when raise_exception then
      if sqlerrm <> '__ggc_rollback__' then
        raise;
      end if;
  end;

  reset role;
  raise notice 'checks do painel de resultados OK (nada persistiu)';
end $$;

do $$
begin
  assert not has_function_privilege('anon', 'public.apuracao_painel(int, boolean)', 'execute'), 'anon executa apuracao_painel';
  assert has_function_privilege('authenticated', 'public.apuracao_painel(int, boolean)', 'execute'), 'authenticated nao executa apuracao_painel';
end $$;

-- ------------------------------------------------ 9. painéis do Awards (rollback)
-- awards_inicio(), urna_painel() e admin_menu_painel(): o que cada um devolve antes e depois de votar,
-- quem pode chamar e o GGC Of The Year sumindo do menu do admin depois de publicar.
do $$
declare
  v_a    uuid := gen_random_uuid();
  v_adm  uuid := gen_random_uuid();
  v_sem  uuid := gen_random_uuid();
  v_p    jsonb;
  v_ok   boolean;
  v_part int;
  v_eleit int;
begin
  begin
    assert not exists (select 1 from public.contas where numero in ('91','92')),
      'numeros 91/92 ja usados; o teste precisa deles livres';
    assert not exists (select 1 from public.edicoes where ano = 2099), 'ano 2099 já tem edição; o teste precisa dele livre';
    update public.eleicao set status = 'fechada', ano = 2099 where id = 1;
    insert into public.contas (email, nome, apelido, numero, role) values
      ('teste-a@ggc.invalid',   'Teste A',   'A',   '91', 'votante'),
      ('teste-b@ggc.invalid',   'Teste B',   'B',   '92', 'votante'),
      ('teste-adm@ggc.invalid', 'Teste Adm', 'Adm', null, 'admin');
    insert into auth.users (id, email) values
      (v_a, 'teste-a@ggc.invalid'), (v_adm, 'teste-adm@ggc.invalid'), (v_sem, 'teste-sem@ggc.invalid');
    update public.eleicao set status = 'aberta' where id = 1;
    -- esperados contados como postgres: o votante só enxerga a própria conta (RLS)
    select count(*) into v_part from public.contas where numero is not null;
    select count(*) into v_eleit from public.contas where user_id is not null;

    -- ---- votante A, antes de votar
    perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_a::text, true);
    set local role authenticated;
    v_p := public.awards_inicio();
    assert v_p->>'status' = 'aberta' and (v_p->>'ano')::int = 2099 and not (v_p->>'votou')::boolean,
      format('awards_inicio antes de votar: %s', v_p);
    assert (v_p->>'categorias')::int = (select count(*) from public.categorias), 'awards_inicio: categorias';
    assert (v_p->>'participantes')::int = v_part,
      'awards_inicio: participantes deveria contar todo mundo com número, inclusive quem vê';
    assert (v_p->>'boas_vindas')::boolean = (select coalesce(boas_vindas_titulo, '') <> '' or coalesce(boas_vindas_texto, '') <> ''
                                              from public.eleicao where id = 1), 'awards_inicio: boas_vindas';
    v_p := public.urna_painel();
    assert v_p->'eleicao'->>'status' = 'aberta' and not (v_p->>'ja_votou')::boolean, 'urna_painel antes de votar';
    assert not exists (select 1 from jsonb_array_elements(v_p->'candidatos') e where e->>'numero' = '91'), 'urna lista o próprio eleitor';
    assert exists (select 1 from jsonb_array_elements(v_p->'candidatos') e where e->>'numero' = '92'), 'urna deveria listar B';
    assert jsonb_array_length(v_p->'candidatos') = (select count(*) from public.candidatos_urna()), 'urna_painel: candidatos';
    assert jsonb_array_length(v_p->'categorias') = (select count(*) from public.categorias), 'urna_painel: categorias';
    v_ok := false;
    begin perform public.admin_menu_painel(); exception when insufficient_privilege then v_ok := true; end;
    assert v_ok, 'votante chamou admin_menu_painel';

    -- ---- A vota em B; os dois painéis passam a dizer que votou
    perform public.votar((select jsonb_agg(jsonb_build_object('categoria_id', id, 'numero', '92')) from public.categorias));
    assert (public.awards_inicio()->>'votou')::boolean, 'awards_inicio depois de votar';
    assert (public.urna_painel()->>'ja_votou')::boolean, 'urna_painel depois de votar';

    -- ---- admin
    perform set_config('request.jwt.claims', json_build_object('sub', v_adm, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_adm::text, true);
    v_p := public.admin_menu_painel();
    assert v_p->'eleicao'->>'status' = 'aberta' and (v_p->'eleicao'->>'ano')::int = 2099, 'admin_menu_painel: eleição';
    assert (v_p->>'votaram')::int = 1, 'admin_menu_painel: deveria contar 1 que votou';
    assert (v_p->>'eleitores')::int = v_eleit, 'admin_menu_painel: eleitores';
    assert (v_p->>'categorias')::int = (select count(*) from public.categorias), 'admin_menu_painel: categorias';
    assert v_p->'ggc'->>'ano' = '2099', 'admin_menu_painel: situação do GGC com a votação aberta';
    reset role;
    update public.eleicao set status = 'publicada' where id = 1;
    set local role authenticated;
    assert public.admin_menu_painel()->'ggc' = 'null'::jsonb, 'admin_menu_painel: sem GGC depois de publicar';

    -- ---- sem conta no GGC
    perform set_config('request.jwt.claims', json_build_object('sub', v_sem, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_sem::text, true);
    v_ok := false;
    begin perform public.awards_inicio(); exception when insufficient_privilege then v_ok := true; end;
    assert v_ok, 'awards_inicio respondeu para quem não tem conta';
    v_ok := false;
    begin perform public.urna_painel(); exception when insufficient_privilege then v_ok := true; end;
    assert v_ok, 'urna_painel respondeu para quem não tem conta';

    raise exception '__ggc_rollback__';
  exception
    when raise_exception then
      if sqlerrm <> '__ggc_rollback__' then
        raise;
      end if;
  end;

  reset role;
  raise notice 'checks dos painéis do Awards OK (nada persistiu)';
end $$;

do $$
begin
  assert not has_function_privilege('anon', 'public.awards_inicio()', 'execute'), 'anon executa awards_inicio';
  assert not has_function_privilege('anon', 'public.urna_painel()', 'execute'), 'anon executa urna_painel';
  assert not has_function_privilege('anon', 'public.admin_menu_painel()', 'execute'), 'anon executa admin_menu_painel';
end $$;

-- ------------------------------------------------ 10. menu, datas e número no bolão (rollback)
-- menu_painel() junta o total de cervejas e o bolão aberto; futebol_painel() traz o número da urna
-- e os dias que faltam; as datas saem de hoje_brasilia() e ano_brasilia(). A janela do bolão é
-- forçada trocando futebol_aberto() dentro da transação; tudo é desfeito no fim.
do $$
declare
  v_a    uuid := gen_random_uuid();
  v_sem  uuid := gen_random_uuid();
  v_ano  int  := public.ano_brasilia();
  v_dias int  := make_date(public.ano_brasilia(), 2, 1) - public.hoje_brasilia();
  v_c    bigint;
  v_p    jsonb;
  v_m    jsonb;
  v_ok   boolean;
begin
  begin
    assert public.hoje_brasilia() = (now() at time zone 'America/Sao_Paulo')::date, 'hoje_brasilia() fora do horário de Brasília';
    assert v_ano = extract(year from now() at time zone 'America/Sao_Paulo')::int, 'ano_brasilia() fora do horário de Brasília';
    assert not exists (select 1 from public.contas where numero = '93'), 'numero 93 ja usado; o teste precisa dele livre';
    insert into public.contas (email, nome, apelido, numero, role) values ('teste-menu-a@ggc.invalid', 'Teste A', 'A', '93', 'votante');
    insert into auth.users (id, email) values (v_a, 'teste-menu-a@ggc.invalid'), (v_sem, 'teste-menu-sem@ggc.invalid');
    insert into public.futebol_competicoes (nome, ativa) values ('Copa Teste 10', true) returning id into v_c;
    -- o total do menu junta o contado fora do site e o log
    insert into public.cervejas_anos (ano, total_externo) values (v_ano, 1000)
      on conflict (ano) do update set total_externo = public.cervejas_anos.total_externo + 1000;
    insert into public.cervejas_log (conta_id, nome, ano, delta)
      select id, nome, v_ano, 7 from public.contas where email = 'teste-menu-a@ggc.invalid';

    -- bolão aberto
    create or replace function public.futebol_aberto()
    returns boolean language sql stable set search_path = '' as $f$ select true $f$;
    perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_a::text, true);
    set local role authenticated;
    v_m := public.menu_painel();
    assert (v_m->>'bolao_aberto')::boolean, 'menu_painel: deveria dizer que o bolão está aberto';
    assert v_m->'cervejas_total' = public.cervejas_painel(null)->'total' and (v_m->>'cervejas_ano')::int = v_ano,
      format('menu_painel: total de cervejas diferente do cervejas_painel: %s', v_m);
    assert (v_m->>'cervejas_total')::int >= 1007, format('menu_painel: faltou somar o total de fora ou o log: %s', v_m);
    perform public.futebol_salvar_palpites(jsonb_build_array(jsonb_build_object('competicao_id', v_c, 'campeao', 'Time Teste')));
    v_p := public.futebol_painel(null);
    assert (v_p->>'dias_restantes')::int = v_dias, format('dias_restantes com o bolão aberto: %s', v_p->'dias_restantes');
    assert exists (select 1 from jsonb_array_elements(v_p->'membros') e where e->>'nome' = 'Teste A' and e->>'numero' = '93'),
      'membro do bolão sem o número da urna';
    assert exists (select 1 from jsonb_array_elements(v_p->'palpites') e where (e->>'competicao_id')::bigint = v_c and e->>'numero' = '93'),
      'palpite sem o número da urna';

    -- bolão fechado
    reset role;
    create or replace function public.futebol_aberto()
    returns boolean language sql stable set search_path = '' as $f$ select false $f$;
    set local role authenticated;
    assert not (public.menu_painel()->>'bolao_aberto')::boolean, 'menu_painel: deveria dizer que o bolão está fechado';
    v_p := public.futebol_painel(v_ano);
    assert v_p->'dias_restantes' = 'null'::jsonb, 'dias_restantes deveria vir null com o bolão fechado';
    assert exists (select 1 from jsonb_array_elements(v_p->'membros') e where e->>'nome' = 'Teste A' and e->>'numero' = '93'),
      'membro do ano fechado sem o número da urna';

    -- sem conta no GGC
    perform set_config('request.jwt.claims', json_build_object('sub', v_sem, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_sem::text, true);
    v_ok := false;
    begin perform public.menu_painel(); exception when insufficient_privilege then v_ok := true; end;
    assert v_ok, 'menu_painel respondeu para quem não tem conta';

    raise exception '__ggc_rollback__';
  exception
    when raise_exception then
      if sqlerrm <> '__ggc_rollback__' then
        raise;
      end if;
  end;

  reset role;
  raise notice 'checks do menu e das datas OK (nada persistiu)';
end $$;

do $$
begin
  assert not has_function_privilege('anon', 'public.menu_painel()', 'execute'), 'anon executa menu_painel';
  assert not has_function_privilege('authenticated', 'public.hoje_brasilia()', 'execute'), 'authenticated executa hoje_brasilia';
  assert not has_function_privilege('authenticated', 'public.ano_brasilia()', 'execute'), 'authenticated executa ano_brasilia';
  assert to_regprocedure('public.cerveja_ano_atual()') is null and to_regprocedure('public.futebol_ano_atual()') is null,
    'as funções de ano antigas ainda existem';
  assert not exists (select 1 from pg_views where schemaname = 'public' and viewname = 'apuracao'), 'a view apuracao ainda existe';
end $$;

-- confirma que nada vazou
do $$
begin
  assert not exists (select 1 from public.contas where email like '%@ggc.invalid'), 'sobrou conta de teste';
  assert not exists (select 1 from auth.users where email like '%@ggc.invalid'), 'sobrou auth.users de teste';
end $$;
