-- Central GGC — 20: a foto dos Resultados vem do cadastro (idempotente)
-- Até aqui, encerrar_votacao() copiava o endereço da foto (contas.foto_url) para apuracoes, junto
-- com nome, apelido e número. Eram duas fontes da foto: quando as fotos foram reduzidas
-- (2026-12-15), o cadastro passou para a versão leve e os resultados de 2025 e 2026 continuaram
-- nas originais pesadas (11 MB). E Participantes apaga o arquivo antigo quando a foto é trocada
-- ou a pessoa é removida, o que quebraria a foto no histórico.
-- Agora apuracoes guarda quem é a pessoa (conta_id) e apuracao_painel() pega a foto atual no
-- cadastro: uma foto por pessoa no site todo. Nome, apelido e número continuam copiados (o
-- resultado do ano não muda se o cadastro mudar). Conta removida: conta_id vira null e a tela
-- mostra as iniciais.

alter table public.apuracoes
  add column if not exists conta_id uuid references public.contas(id) on delete set null;

-- liga as linhas já congeladas à conta pelo endereço da foto copiada (.../contas/<id da conta>-...)
do $$
begin
  if exists (select 1 from information_schema.columns
              where table_schema = 'public' and table_name = 'apuracoes' and column_name = 'foto_url') then
    update public.apuracoes a set conta_id = c.id
      from public.contas c
     where a.conta_id is null
       and substring(a.foto_url from '/contas/([0-9a-f-]{36})-') = c.id::text;
  end if;
end $$;

-- encerrar_votacao(): igual à do 09_elegibilidade_ggc.sql, mas congela conta_id no lugar da foto
create or replace function public.encerrar_votacao()
returns void language plpgsql security definer set search_path = '' as $$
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
    (ano, categoria_ordem, categoria_titulo, principal, tipo, numero, nome, apelido, conta_id, votos)
  select v_ano, c.ordem, c.titulo, c.principal, v.tipo,
         t.numero, t.nome, t.apelido, t.id, count(*)::int
    from public.votos v
    join public.categorias c on c.id = v.categoria_id
    left join public.contas t on t.id = v.conta_id
   where v.ano = v_ano
   group by c.id, c.ordem, c.titulo, c.principal, v.tipo, t.id, t.numero, t.nome, t.apelido;

  update public.eleicao set status = 'encerrada', atualizado_em = now() where id = 1;
end;
$$;

-- apuracao_painel(): igual à do 19_apuracao_painel.sql, mas a foto do congelado vem do cadastro
create or replace function public.apuracao_painel(p_ano int default null, p_como_votante boolean default false)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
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
                         'principal', a.principal, 'multipla', a.multipla, 'tipo', a.tipo,
                         'numero', a.numero, 'nome', a.nome, 'apelido', a.apelido,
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
                     'categoria_id', v.categoria_id, 'tipo', v.tipo, 'votos', v.votos,
                     'conta_id', c.id, 'numero', c.numero, 'nome', c.nome,
                     'apelido', c.apelido, 'foto_url', c.foto_url))
                     from (select x.categoria_id, x.conta_id, x.tipo, count(*)::int as votos
                             from public.votos x
                            where x.ano = v_ano_atual and x.categoria_id is not null
                            group by x.categoria_id, x.conta_id, x.tipo) v
                     left join public.contas c on c.id = v.conta_id), '[]'::jsonb)
  );
end;
$$;

-- a cópia do endereço da foto sai: nada mais lê nem grava
alter table public.apuracoes drop column if exists foto_url;
