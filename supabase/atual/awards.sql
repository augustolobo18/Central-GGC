-- Central GGC — retrato do banco: GGC Awards (inclui sugestões) (gerado em 2026-12-15 por supabase/atual/gerar.sql)
-- NÃO RODE ESTE ARQUIVO. É só para ler como o banco está agora. Mudança no banco é migração
-- numerada em supabase/ (NN_nome.sql); depois de aplicar, gere este retrato de novo.

-- =============================== tabelas ===============================

create table public.categorias (
  id uuid default gen_random_uuid() not null,
  ordem integer default 0 not null,
  titulo text not null,
  descricao text,
  principal boolean default false not null,
  constraint categorias_pkey PRIMARY KEY (id)
);
CREATE UNIQUE INDEX categorias_uma_principal ON public.categorias USING btree (principal) WHERE principal;
alter table public.categorias enable row level security;
grant delete, insert, maintain, select, update on public.categorias to authenticated;
create policy categorias_delete on public.categorias for delete to authenticated
  using (( SELECT e_admin() AS e_admin));
create policy categorias_insert on public.categorias for insert to authenticated
  with check (( SELECT e_admin() AS e_admin));
create policy categorias_select on public.categorias for select to authenticated
  using (true);
create policy categorias_update on public.categorias for update to authenticated
  using (( SELECT e_admin() AS e_admin))
  with check (( SELECT e_admin() AS e_admin));
CREATE TRIGGER travar_categorias_durante_votacao BEFORE INSERT OR DELETE OR UPDATE ON public.categorias FOR EACH ROW EXECUTE FUNCTION travar_categorias_durante_votacao();
CREATE TRIGGER unica_principal BEFORE INSERT OR UPDATE OF principal ON public.categorias FOR EACH ROW EXECUTE FUNCTION categoria_unica_principal();

create table public.eleicao (
  id integer not null,
  ano integer not null,
  status text default 'fechada'::text not null,
  atualizado_em timestamp with time zone default now() not null,
  boas_vindas_titulo text,
  boas_vindas_texto text,
  constraint eleicao_pkey PRIMARY KEY (id),
  constraint eleicao_id_check CHECK ((id = 1)),
  constraint eleicao_status_check CHECK ((status = ANY (ARRAY['fechada'::text, 'aberta'::text, 'encerrada'::text, 'publicada'::text])))
);
alter table public.eleicao enable row level security;
grant maintain, select on public.eleicao to authenticated;
create policy eleicao_select on public.eleicao for select to authenticated
  using (true);
alter publication supabase_realtime add table public.eleicao;

create table public.comparecimento (
  ano integer not null,
  user_id uuid not null,
  constraint comparecimento_pkey PRIMARY KEY (ano, user_id)
);
alter table public.comparecimento enable row level security;
grant maintain, select on public.comparecimento to authenticated;
create policy comparecimento_select on public.comparecimento for select to authenticated
  using (((user_id = ( SELECT auth.uid() AS uid)) OR ( SELECT e_admin() AS e_admin)));
alter publication supabase_realtime add table public.comparecimento;

create table public.votos (
  id uuid default gen_random_uuid() not null,
  ano integer not null,
  categoria_id uuid,
  conta_id uuid,
  constraint votos_pkey PRIMARY KEY (id),
  constraint votos_categoria_id_fkey FOREIGN KEY (categoria_id) REFERENCES categorias(id) ON DELETE SET NULL,
  constraint votos_conta_id_fkey FOREIGN KEY (conta_id) REFERENCES contas(id) ON DELETE SET NULL
);
CREATE INDEX votos_ano_categoria ON public.votos USING btree (ano, categoria_id);
alter table public.votos enable row level security;
grant maintain, select on public.votos to authenticated;
create policy votos_select on public.votos for select to authenticated
  using (( SELECT e_admin() AS e_admin));

create table public.edicoes (
  ano integer not null,
  eleitores integer not null,
  votaram integer not null,
  encerrada_em timestamp with time zone default now() not null,
  publicada_em timestamp with time zone,
  constraint edicoes_pkey PRIMARY KEY (ano)
);
alter table public.edicoes enable row level security;
grant maintain, select on public.edicoes to authenticated;
create policy edicoes_select on public.edicoes for select to authenticated
  using ((( SELECT e_admin() AS e_admin) OR (publicada_em IS NOT NULL)));

create table public.apuracoes (
  id uuid default gen_random_uuid() not null,
  ano integer not null,
  categoria_ordem integer not null,
  categoria_titulo text not null,
  principal boolean default false not null,
  numero text,
  nome text,
  apelido text,
  votos integer not null,
  multipla boolean default false not null,
  conta_id uuid,
  constraint apuracoes_pkey PRIMARY KEY (id),
  constraint apuracoes_ano_fkey FOREIGN KEY (ano) REFERENCES edicoes(ano) ON DELETE CASCADE,
  constraint apuracoes_conta_id_fkey FOREIGN KEY (conta_id) REFERENCES contas(id) ON DELETE SET NULL
);
CREATE INDEX apuracoes_ano ON public.apuracoes USING btree (ano);
alter table public.apuracoes enable row level security;
grant maintain, select on public.apuracoes to authenticated;
create policy apuracoes_select on public.apuracoes for select to authenticated
  using ((( SELECT e_admin() AS e_admin) OR (EXISTS ( SELECT 1
   FROM edicoes d
  WHERE ((d.ano = apuracoes.ano) AND (d.publicada_em IS NOT NULL))))));

create table public.vencedores_ggc (
  ano integer not null,
  conta_id uuid,
  nome text not null,
  constraint vencedores_ggc_pkey PRIMARY KEY (ano),
  constraint vencedores_ggc_conta_id_fkey FOREIGN KEY (conta_id) REFERENCES contas(id) ON DELETE SET NULL,
  constraint vencedores_ggc_ano_check CHECK (((ano >= 2000) AND (ano <= 2100)))
);
alter table public.vencedores_ggc enable row level security;
grant maintain, select on public.vencedores_ggc to authenticated;
create policy vencedores_ggc_select on public.vencedores_ggc for select to authenticated
  using ((( SELECT e_admin() AS e_admin) OR (EXISTS ( SELECT 1
   FROM edicoes d
  WHERE ((d.ano = vencedores_ggc.ano) AND (d.publicada_em IS NOT NULL))))));

create table public.sugestoes_categorias (
  id bigint generated always as identity,
  conta_id uuid,
  nome text not null,
  texto text not null,
  criado_em timestamp with time zone default now() not null,
  editado_em timestamp with time zone,
  constraint sugestoes_categorias_pkey PRIMARY KEY (id),
  constraint sugestoes_categorias_conta_id_fkey FOREIGN KEY (conta_id) REFERENCES contas(id) ON DELETE SET NULL,
  constraint sugestoes_categorias_texto_check CHECK (((texto = upper(texto)) AND ((char_length(texto) >= 1) AND (char_length(texto) <= 100))))
);
CREATE INDEX sugestoes_categorias_conta ON public.sugestoes_categorias USING btree (conta_id);
alter table public.sugestoes_categorias enable row level security;
grant maintain, select on public.sugestoes_categorias to authenticated;
create policy sugestoes_categorias_select on public.sugestoes_categorias for select to authenticated
  using (((conta_id = ( SELECT minha_conta() AS minha_conta)) OR ( SELECT e_admin() AS e_admin)));

-- =============================== funções ================================

CREATE OR REPLACE FUNCTION public.abrir_votacao()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.e_admin() then
    raise exception 'Apenas admin' using errcode = '42501';
  end if;
  if not exists (select 1 from public.categorias) then
    raise exception 'Cadastre as categorias antes de abrir a votação';
  end if;
  if not exists (select 1 from public.categorias where principal) then
    raise exception 'Marque o GGC Of The Year (categoria principal) antes de abrir a votação';
  end if;
  update public.eleicao set status = 'aberta', atualizado_em = now()
   where id = 1 and status = 'fechada';
  if not found then
    raise exception 'A votação só pode ser aberta quando está fechada';
  end if;
end;
$function$;
grant execute on function public.abrir_votacao() to authenticated;

CREATE OR REPLACE FUNCTION public.admin_menu_painel()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_el public.eleicao;
begin
  if not public.e_admin() then
    raise exception 'Apenas admin' using errcode = '42501';
  end if;
  select * into v_el from public.eleicao e where e.id = 1;
  return jsonb_build_object(
    'eleicao',    jsonb_build_object('ano', v_el.ano, 'status', v_el.status,
                                     'boas_vindas_titulo', v_el.boas_vindas_titulo,
                                     'boas_vindas_texto', v_el.boas_vindas_texto),
    'eleitores',  (select count(*)::int from public.contas c where c.user_id is not null),
    'categorias', (select count(*)::int from public.categorias),
    'votaram',    public.qtd_que_votaram(),
    -- GGC Of The Year (vencedor, empate, quem está fora): com os resultados publicados a tela não usa
    'ggc',        case when v_el.status = 'publicada' then null else public.situacao_ggc() end
  );
end;
$function$;
grant execute on function public.admin_menu_painel() to authenticated;

CREATE OR REPLACE FUNCTION public.apagar_sugestao(p_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_conta uuid := public.minha_conta();
begin
  if v_conta is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;

  delete from public.sugestoes_categorias s
   where s.id = p_id and (s.conta_id = v_conta or public.minha_role() = 'dev');

  if not found then
    raise exception 'Só dá para apagar as suas sugestões.';
  end if;
end;
$function$;
grant execute on function public.apagar_sugestao(p_id bigint) to authenticated;

CREATE OR REPLACE FUNCTION public.apuracao_painel(p_ano integer DEFAULT NULL::integer, p_como_votante boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_admin     boolean := public.e_admin() and not coalesce(p_como_votante, false);
  v_ano_atual int;
  v_status    text;
  v_anos      int[];
  v_liberado  boolean;
  v_ano       int := p_ano;
  v_base      jsonb;
  v_ed        public.edicoes;
begin
  if public.minha_conta() is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;

  select e.ano, e.status into v_ano_atual, v_status from public.eleicao e where e.id = 1;

  -- anos encerrados que quem chamou pode ver, mais recente primeiro
  select coalesce(array_agg(d.ano order by d.ano desc), '{}') into v_anos
    from public.edicoes d where v_admin or d.publicada_em is not null;

  -- ano atual: admin sempre; votante só com o resultado publicado
  v_liberado := v_admin or (v_status = 'publicada' and v_ano_atual = any(v_anos));

  -- o ano atual e anos que quem chamou não pode ver valem como "o atual"
  if v_ano is not null and (v_ano = v_ano_atual or not v_ano = any(v_anos)) then
    v_ano := null;
  end if;
  -- votante com o ano atual bloqueado cai no ano publicado mais recente
  if v_ano is null and not v_liberado then
    select max(a) into v_ano from unnest(v_anos) a where a <> v_ano_atual;
  end if;

  v_base := jsonb_build_object('ano_atual', v_ano_atual, 'status', v_status,
                               'anos', to_jsonb(v_anos), 'ano_sel', v_ano);

  if v_ano is null and not v_liberado then
    return v_base || jsonb_build_object('modo', 'sem_publicados', 'ano', v_ano_atual);
  end if;
  if v_ano is null and v_status = 'fechada' then
    return v_base || jsonb_build_object('modo', 'fechada', 'ano', v_ano_atual);
  end if;
  -- ano atual encerrado: o resultado final é o congelado no encerramento
  if v_ano is null and v_status in ('encerrada', 'publicada') and v_ano_atual = any(v_anos) then
    v_ano := v_ano_atual;
  end if;

  if v_ano is not null then
    select * into v_ed from public.edicoes d where d.ano = v_ano;
    return v_base || jsonb_build_object(
      'modo',         'congelado',
      'ano',          v_ano,
      'eleitores',    v_ed.eleitores,
      'votaram',      v_ed.votaram,
      'encerrada_em', v_ed.encerrada_em,
      'publicada_em', v_ed.publicada_em,
      -- vencedor oficial do GGC Of The Year (no empate, o escolhido pelo dev)
      'vencedor',     (select v.nome from public.vencedores_ggc v where v.ano = v_ano),
      -- nome, apelido e número são os do ano; a foto é a atual do cadastro (conta removida: sem foto)
      'linhas',       coalesce((select jsonb_agg(jsonb_build_object(
                         'categoria_ordem', a.categoria_ordem, 'categoria_titulo', a.categoria_titulo,
                         'principal', a.principal, 'multipla', a.multipla, 'numero', a.numero, 'nome', a.nome, 'apelido', a.apelido,
                         'foto_url', t.foto_url, 'votos', a.votos))
                         from public.apuracoes a
                         left join public.contas t on t.id = a.conta_id
                        where a.ano = v_ano), '[]'::jsonb)
    );
  end if;

  -- votação aberta do ano atual: ao vivo, contada dos votos. Só admin chega aqui
  -- (votante sem o ano atual liberado parou acima), mas a conferência fica.
  if not v_admin then
    raise exception 'Apenas admin' using errcode = '42501';
  end if;

  return v_base || jsonb_build_object(
    'modo',       'ao_vivo',
    'ano',        v_ano_atual,
    'eleitores',  (select count(*)::int from public.contas c where c.user_id is not null),
    'votaram',    (select count(*)::int from public.comparecimento p where p.ano = v_ano_atual),
    'categorias', coalesce((select jsonb_agg(jsonb_build_object(
                     'id', c.id, 'titulo', c.titulo, 'principal', c.principal, 'ordem', c.ordem)
                     order by c.ordem)
                     from public.categorias c), '[]'::jsonb),
    -- conta removida depois do voto: vem sem nome e a tela mostra "Participante removido"
    'linhas',     coalesce((select jsonb_agg(jsonb_build_object(
                     'categoria_id', v.categoria_id, 'votos', v.votos,
                     'conta_id', c.id, 'numero', c.numero, 'nome', c.nome,
                     'apelido', c.apelido, 'foto_url', c.foto_url))
                     from (select x.categoria_id, x.conta_id, count(*)::int as votos
                             from public.votos x
                            where x.ano = v_ano_atual and x.categoria_id is not null
                            group by x.categoria_id, x.conta_id) v
                     left join public.contas c on c.id = v.conta_id), '[]'::jsonb)
  );
end;
$function$;
grant execute on function public.apuracao_painel(p_ano integer, p_como_votante boolean) to authenticated;

CREATE OR REPLACE FUNCTION public.awards_inicio()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_el public.eleicao;
begin
  if public.minha_conta() is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;
  select * into v_el from public.eleicao e where e.id = 1;
  return jsonb_build_object(
    'ano',           v_el.ano,
    'status',        v_el.status,
    -- "Começar a votar" passa pelas boas-vindas só quando o admin escreveu um recado
    'boas_vindas',   coalesce(v_el.boas_vindas_titulo, '') <> '' or coalesce(v_el.boas_vindas_texto, '') <> '',
    'votou',         public.ja_votei(),
    'categorias',    (select count(*)::int from public.categorias),
    -- todo mundo com número, inclusive quem está vendo a tela
    'participantes', (select count(*)::int from public.contas c where c.numero is not null)
  );
end;
$function$;
grant execute on function public.awards_inicio() to authenticated;

CREATE OR REPLACE FUNCTION public.bloqueados_principal()
 RETURNS SETOF uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select id from public.contas where role = 'admin'
  union
  select conta_id from public.vencedores_em_carencia()
$function$;
-- execute: só o próprio banco e o service role (nada para anon/authenticated)

CREATE OR REPLACE FUNCTION public.candidatos_urna()
 RETURNS TABLE(id uuid, numero text, nome text, apelido text, foto_url text, bloqueado_principal boolean, venceu_em integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select c.id, c.numero, c.nome, c.apelido, c.foto_url,
         c.id in (select public.bloqueados_principal()) as bloqueado_principal,
         (select max(x.ano) from public.vencedores_em_carencia() x where x.conta_id = c.id) as venceu_em
    from public.contas c
   where c.numero is not null
     and public.minha_conta() is not null
     and c.id <> public.minha_conta()
   order by c.nome
$function$;
grant execute on function public.candidatos_urna() to authenticated;

CREATE OR REPLACE FUNCTION public.categoria_unica_principal()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if new.principal then
    update public.categorias set principal = false
     where principal and id <> new.id;
  end if;
  return new;
end;
$function$;
-- execute: só o próprio banco e o service role (nada para anon/authenticated)

CREATE OR REPLACE FUNCTION public.definir_ano(p_ano integer, p_limpar_categorias boolean DEFAULT false)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_status text;
begin
  if not public.e_admin() then
    raise exception 'Apenas admin' using errcode = '42501';
  end if;
  if p_ano is null or p_ano < 2000 or p_ano > 2100 then
    raise exception 'Ano inválido';
  end if;
  select status into v_status from public.eleicao where id = 1;
  if v_status = 'aberta' then
    raise exception 'Encerre a votação antes de mudar o ano';
  end if;
  if v_status = 'encerrada' then
    raise exception 'Publique os resultados antes de começar um novo ano';
  end if;
  if exists (select 1 from public.edicoes where ano = p_ano)
     or exists (select 1 from public.vencedores_ggc where ano = p_ano) then
    raise exception 'O ano % já foi encerrado', p_ano;
  end if;

  update public.eleicao set ano = p_ano, status = 'fechada', atualizado_em = now() where id = 1;

  if p_limpar_categorias then
    delete from public.categorias where true;
  end if;
end;
$function$;
grant execute on function public.definir_ano(p_ano integer, p_limpar_categorias boolean) to authenticated;

CREATE OR REPLACE FUNCTION public.desempatar(p_conta uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_ano int;
begin
  if public.minha_role() is distinct from 'dev' then
    raise exception 'Só o dev pode desempatar' using errcode = '42501';
  end if;
  select ano into v_ano from public.eleicao where id = 1 and status = 'encerrada';
  if v_ano is null then
    raise exception 'Só dá para desempatar com a votação encerrada (antes de publicar)';
  end if;
  if exists (select 1 from public.vencedores_ggc where ano = v_ano) then
    raise exception 'O GGC Of The Year de % já tem vencedor', v_ano;
  end if;
  if not exists (select 1 from public.topo_principal(v_ano) where conta_id = p_conta) then
    raise exception 'Escolha um dos empatados';
  end if;
  insert into public.vencedores_ggc (ano, conta_id, nome)
  select v_ano, c.id, c.nome from public.contas c where c.id = p_conta;
end;
$function$;
grant execute on function public.desempatar(p_conta uuid) to authenticated;

CREATE OR REPLACE FUNCTION public.editar_sugestao(p_id bigint, p_texto text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_conta uuid := public.minha_conta();
  v_texto text;
  v_em    timestamptz;
begin
  if v_conta is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;

  v_texto := public.normalizar_sugestao(p_texto);

  update public.sugestoes_categorias s
     set texto = v_texto, editado_em = now()
   where s.id = p_id and (s.conta_id = v_conta or public.minha_role() = 'dev')
  returning s.editado_em into v_em;

  if not found then
    raise exception 'Só dá para editar as suas sugestões.';
  end if;

  return jsonb_build_object('id', p_id, 'texto', v_texto, 'editado_em', v_em);
end;
$function$;
grant execute on function public.editar_sugestao(p_id bigint, p_texto text) to authenticated;

CREATE OR REPLACE FUNCTION public.encerrar_votacao()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_ano int;
  v_vencedor uuid;
begin
  if not public.e_admin() then
    raise exception 'Apenas admin' using errcode = '42501';
  end if;

  select ano into v_ano from public.eleicao where id = 1 and status = 'aberta';
  if v_ano is null then
    raise exception 'A votação não está aberta';
  end if;

  insert into public.edicoes (ano, eleitores, votaram)
  values (
    v_ano,
    (select count(*) from public.contas where user_id is not null),
    (select count(*) from public.comparecimento where ano = v_ano)
  );

  -- vencedor só se for único; empate fica sem linha até o dev desempatar
  if (select count(*) from public.topo_principal(v_ano)) = 1 then
    select conta_id into v_vencedor from public.topo_principal(v_ano);
    insert into public.vencedores_ggc (ano, conta_id, nome)
    select v_ano, c.id, c.nome from public.contas c where c.id = v_vencedor;
  end if;

  insert into public.apuracoes
    (ano, categoria_ordem, categoria_titulo, principal, numero, nome, apelido, conta_id, votos)
  select v_ano, c.ordem, c.titulo, c.principal,
         t.numero, t.nome, t.apelido, t.id, count(*)::int
    from public.votos v
    join public.categorias c on c.id = v.categoria_id
    left join public.contas t on t.id = v.conta_id
   where v.ano = v_ano
   group by c.id, c.ordem, c.titulo, c.principal, t.id, t.numero, t.nome, t.apelido;

  update public.eleicao set status = 'encerrada', atualizado_em = now() where id = 1;
end;
$function$;
grant execute on function public.encerrar_votacao() to authenticated;

CREATE OR REPLACE FUNCTION public.ja_votei()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.comparecimento p
      join public.eleicao e on e.id = 1 and e.ano = p.ano
     where p.user_id = auth.uid()
  )
$function$;
grant execute on function public.ja_votei() to authenticated;

CREATE OR REPLACE FUNCTION public.limpar_categorias()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.e_admin() then
    raise exception 'Apenas admin' using errcode = '42501';
  end if;
  if (select status from public.eleicao where id = 1) = 'aberta' then
    raise exception 'As categorias não podem ser alteradas com a votação aberta';
  end if;
  delete from public.categorias where true;
end;
$function$;
grant execute on function public.limpar_categorias() to authenticated;

CREATE OR REPLACE FUNCTION public.listar_sugestoes()
 RETURNS TABLE(id bigint, texto text, criado_em timestamp with time zone, editado_em timestamp with time zone, minha boolean, pode_mexer boolean, conta_id uuid, nome text, apelido text, numero text, foto_url text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select s.id, s.texto, s.criado_em, s.editado_em,
         s.conta_id is not null and s.conta_id = public.minha_conta(),
         (s.conta_id is not null and s.conta_id = public.minha_conta()) or public.minha_role() = 'dev',
         s.conta_id, coalesce(c.nome, s.nome), c.apelido, c.numero, c.foto_url
    from public.sugestoes_categorias s
    left join public.contas c on c.id = s.conta_id
   where public.minha_conta() is not null
   order by s.criado_em desc, s.id desc
$function$;
grant execute on function public.listar_sugestoes() to authenticated;

CREATE OR REPLACE FUNCTION public.normalizar_sugestao(p_texto text)
 RETURNS text
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare
  v_texto text;
begin
  -- espaços, tabs e quebras de linha viram um espaço só; depois tudo maiúsculo
  v_texto := upper(btrim(regexp_replace(coalesce(p_texto, ''), '\s+', ' ', 'g')));
  if v_texto = '' then
    raise exception 'Escreva a sugestão antes de enviar.';
  end if;
  if char_length(v_texto) > 100 then
    raise exception 'A sugestão pode ter até 100 caracteres.';
  end if;
  return v_texto;
end;
$function$;
-- execute: só o próprio banco e o service role (nada para anon/authenticated)

CREATE OR REPLACE FUNCTION public.publicar_resultados()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_ano  int;
  v_venc uuid;
begin
  if not public.e_admin() then
    raise exception 'Apenas admin' using errcode = '42501';
  end if;
  select ano into v_ano from public.eleicao where id = 1 and status = 'encerrada';
  if v_ano is null then
    raise exception 'Só dá para publicar com a votação encerrada';
  end if;

  select conta_id into v_venc from public.vencedores_ggc where ano = v_ano;
  if not found and exists (select 1 from public.topo_principal(v_ano)) then
    raise exception 'O GGC Of The Year de % empatou: o dev precisa escolher o vencedor antes de publicar', v_ano;
  end if;

  update public.edicoes set publicada_em = now() where ano = v_ano;

  -- bastão: vencedor vira admin, admin atual volta a votante (dev continua dev)
  if v_venc is not null then
    perform set_config('ggc.troca_automatica', 'on', true);
    update public.contas set role = 'votante' where role = 'admin' and id <> v_venc;
    update public.contas set role = 'admin' where id = v_venc and role = 'votante';
    perform set_config('ggc.troca_automatica', 'off', true);
  end if;

  update public.eleicao set status = 'publicada', atualizado_em = now() where id = 1;
end;
$function$;
grant execute on function public.publicar_resultados() to authenticated;

CREATE OR REPLACE FUNCTION public.qtd_que_votaram()
 RETURNS integer
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.e_admin() then
    raise exception 'Apenas admin' using errcode = '42501';
  end if;
  return (select count(*)::int from public.comparecimento p
            join public.eleicao e on e.id = 1 and e.ano = p.ano);
end;
$function$;
grant execute on function public.qtd_que_votaram() to authenticated;

CREATE OR REPLACE FUNCTION public.salvar_boas_vindas(p_titulo text, p_texto text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.e_admin() then
    raise exception 'Apenas admin' using errcode = '42501';
  end if;
  if length(coalesce(p_titulo, '')) > 200 then
    raise exception 'Título muito longo (máx. 200 caracteres)';
  end if;
  if length(coalesce(p_texto, '')) > 8000 then
    raise exception 'Texto muito longo (máx. 8000 caracteres)';
  end if;
  update public.eleicao
     set boas_vindas_titulo = nullif(btrim(p_titulo), ''),
         boas_vindas_texto  = nullif(btrim(p_texto), ''),
         atualizado_em = now()
   where id = 1;
end;
$function$;
grant execute on function public.salvar_boas_vindas(p_titulo text, p_texto text) to authenticated;

CREATE OR REPLACE FUNCTION public.situacao_ggc()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_ano int;
  v_venc uuid;
begin
  if not public.e_admin() then
    raise exception 'Apenas admin' using errcode = '42501';
  end if;
  select ano into v_ano from public.eleicao where id = 1;
  select conta_id into v_venc from public.vencedores_ggc where ano = v_ano;
  return jsonb_build_object(
    'ano', v_ano,
    'vencedor', (select jsonb_build_object('id', c.id, 'nome', c.nome, 'apelido', c.apelido, 'numero', c.numero)
                   from public.contas c where c.id = v_venc),
    'empatados', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'nome', c.nome, 'apelido', c.apelido, 'numero', c.numero) order by c.nome)
                             from public.topo_principal(v_ano) t join public.contas c on c.id = t.conta_id), '[]'::jsonb),
    'fora', coalesce((select jsonb_agg(jsonb_build_object('nome', c.nome, 'apelido', c.apelido,
                                                          'admin', c.role = 'admin', 'venceu_em', x.ano)
                                       order by x.ano desc nulls first, c.nome)
                        from public.contas c
                        left join (select conta_id, max(ano) as ano from public.vencedores_em_carencia()
                                    group by conta_id) x on x.conta_id = c.id
                       where c.id in (select public.bloqueados_principal())), '[]'::jsonb)
  );
end;
$function$;
grant execute on function public.situacao_ggc() to authenticated;

CREATE OR REPLACE FUNCTION public.sugerir_categoria(p_texto text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_conta uuid;
  v_nome  text;
  v_texto text;
  v_id    bigint;
  v_em    timestamptz;
begin
  select c.id, c.nome into v_conta, v_nome from public.contas c where c.user_id = auth.uid();
  if v_conta is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;

  v_texto := public.normalizar_sugestao(p_texto);

  insert into public.sugestoes_categorias (conta_id, nome, texto)
  values (v_conta, v_nome, v_texto)
  returning id, criado_em into v_id, v_em;

  return jsonb_build_object('id', v_id, 'texto', v_texto, 'criado_em', v_em);
end;
$function$;
grant execute on function public.sugerir_categoria(p_texto text) to authenticated;

CREATE OR REPLACE FUNCTION public.topo_principal(p_ano integer)
 RETURNS TABLE(conta_id uuid, votos integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with contagem as (
    select v.conta_id, count(*)::int as votos
      from public.votos v
      join public.categorias c on c.id = v.categoria_id and c.principal
     where v.ano = p_ano and v.conta_id is not null
     group by v.conta_id
  )
  select conta_id, votos from contagem
   where votos = (select max(votos) from contagem)
$function$;
-- execute: só o próprio banco e o service role (nada para anon/authenticated)

CREATE OR REPLACE FUNCTION public.travar_categorias_durante_votacao()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if (select status from public.eleicao where id = 1) = 'aberta' then
    raise exception 'As categorias não podem ser alteradas com a votação aberta';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end;
$function$;
-- execute: só o próprio banco e o service role (nada para anon/authenticated)

CREATE OR REPLACE FUNCTION public.urna_painel()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if public.minha_conta() is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'eleicao',    (select jsonb_build_object('ano', e.ano, 'status', e.status) from public.eleicao e where e.id = 1),
    'ja_votou',   public.ja_votei(),
    -- sem o próprio eleitor, com quem está fora do GGC Of The Year marcado
    'candidatos', coalesce((select jsonb_agg(to_jsonb(c) order by c.nome) from public.candidatos_urna() c), '[]'::jsonb),
    'categorias', coalesce((select jsonb_agg(jsonb_build_object(
                     'id', c.id, 'ordem', c.ordem, 'titulo', c.titulo, 'descricao', c.descricao, 'principal', c.principal)
                     order by c.ordem)
                     from public.categorias c), '[]'::jsonb)
  );
end;
$function$;
grant execute on function public.urna_painel() to authenticated;

CREATE OR REPLACE FUNCTION public.vencedores_em_carencia()
 RETURNS TABLE(conta_id uuid, ano integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select v.conta_id, v.ano
    from public.vencedores_ggc v
    join public.eleicao e on e.id = 1
   where v.conta_id is not null
     and v.ano >= e.ano - 3
     and v.ano < e.ano
$function$;
-- execute: só o próprio banco e o service role (nada para anon/authenticated)

CREATE OR REPLACE FUNCTION public.votar(p_votos jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid       uuid := auth.uid();
  v_conta     uuid;
  v_ano       int;
  v_status    text;
  v_n         int;
  v_linhas    int;
  v_invalido  record;
begin
  if v_uid is null then
    raise exception 'Faça login para votar' using errcode = '28000';
  end if;
  select id into v_conta from public.contas where user_id = v_uid;
  if v_conta is null then
    raise exception 'Sua conta não está autorizada a votar' using errcode = '42501';
  end if;
  select ano, status into v_ano, v_status from public.eleicao where id = 1;
  if v_status is distinct from 'aberta' then
    raise exception 'A votação não está aberta';
  end if;
  if p_votos is null or jsonb_typeof(p_votos) <> 'array' then
    raise exception 'Formato de votos inválido';
  end if;
  select count(*) into v_n from public.categorias;
  if v_n = 0 then
    raise exception 'Não há categorias para votar';
  end if;
  if jsonb_array_length(p_votos) <> v_n
     or (select count(*) from public.categorias c
          where exists (select 1 from jsonb_array_elements(p_votos) x(v)
                         where x.v ->> 'categoria_id' = c.id::text)) <> v_n then
    raise exception 'É preciso um voto para cada categoria';
  end if;
  select c.titulo, j.v ->> 'numero' as numero into v_invalido
    from public.categorias c
    cross join lateral (
      select x.v as v from jsonb_array_elements(p_votos) x(v)
       where x.v ->> 'categoria_id' = c.id::text
       limit 1
    ) j
    left join public.contas t
           on t.numero = (j.v ->> 'numero')
          and t.id <> v_conta
          and not (c.principal and t.id in (select public.bloqueados_principal()))
   where t.id is null
   limit 1;
  if found then
    raise exception 'Número % inválido em %: escolha um candidato da lista', coalesce(v_invalido.numero, '(vazio)'), v_invalido.titulo;
  end if;
  insert into public.comparecimento (ano, user_id) values (v_ano, v_uid)
  on conflict do nothing;
  get diagnostics v_linhas = row_count;
  if v_linhas = 0 then
    raise exception 'Você já votou';
  end if;
  insert into public.votos (ano, categoria_id, conta_id)
  select v_ano, c.id, t.id
    from public.categorias c
    cross join lateral (
      select x.v as v from jsonb_array_elements(p_votos) x(v)
       where x.v ->> 'categoria_id' = c.id::text
       limit 1
    ) j
    join public.contas t on t.numero = (j.v ->> 'numero')
   order by random();
end;
$function$;
grant execute on function public.votar(p_votos jsonb) to authenticated;
