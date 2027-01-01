-- Central GGC — 28: registrar cerveja por um atalho no celular, iPhone ou Android (idempotente)
--   cervejas_atalho            a chave do atalho de cada membro (uma por pessoa; só o hash fica no banco)
--   cervejas_atalho_situacao() o membro vê se tem chave, desde quando e o último uso
--   cervejas_atalho_gerar()    cria a chave e a devolve, só desta vez; a anterior para de valer
--   cervejas_atalho_revogar()  desativa a chave
--   cerveja_pelo_atalho(chave) o atalho chama sem login: soma UMA cerveja para o dono da chave.
--                              É tudo o que a chave permite. Repetição em menos de 10 segundos não conta.

-- ------------------------------------------------------------ chaves
create table if not exists public.cervejas_atalho (
  conta_id   uuid primary key references public.contas(id) on delete cascade,
  chave_hash bytea not null unique,
  criado_em  timestamptz not null default now(),
  usado_em   timestamptz
);
-- sem policy e sem grant: só as funções abaixo leem e escrevem
alter table public.cervejas_atalho enable row level security;
revoke all on public.cervejas_atalho from public, anon, authenticated;

-- ------------------------------------------------------------ o membro cuida da própria chave
create or replace function public.cervejas_atalho_situacao()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_conta uuid := public.minha_conta();
begin
  if v_conta is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;
  return coalesce(
    (select jsonb_build_object('ativa', true, 'criado_em', a.criado_em, 'usado_em', a.usado_em)
       from public.cervejas_atalho a where a.conta_id = v_conta),
    jsonb_build_object('ativa', false));
end;
$$;

create or replace function public.cervejas_atalho_gerar()
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_conta uuid := public.minha_conta();
  v_chave text := 'ggc_' || replace(gen_random_uuid()::text, '-', '');   -- 122 bits aleatórios
begin
  if v_conta is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;
  insert into public.cervejas_atalho (conta_id, chave_hash)
  values (v_conta, sha256(convert_to(v_chave, 'UTF8')))
  on conflict (conta_id) do update
    set chave_hash = excluded.chave_hash, criado_em = now(), usado_em = null;
  return v_chave;
end;
$$;

create or replace function public.cervejas_atalho_revogar()
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_conta uuid := public.minha_conta();
begin
  if v_conta is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;
  delete from public.cervejas_atalho where conta_id = v_conta;
end;
$$;

-- ------------------------------------------------------------ o atalho registra
-- Sempre devolve 'mensagem', também quando não registra: o atalho só mostra esse texto.
create or replace function public.cerveja_pelo_atalho(p_chave text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_ano     int := public.ano_brasilia();
  v_conta   uuid;
  v_usado   timestamptz;
  v_nome    text;
  v_apelido text;
  v_total   int;
  v_nova    boolean;
begin
  -- a linha da chave fica travada até o fim: dois pedidos juntos entram um de cada vez
  select a.conta_id, a.usado_em into v_conta, v_usado
    from public.cervejas_atalho a
   where a.chave_hash = sha256(convert_to(trim(p_chave), 'UTF8'))
     for update;
  if v_conta is null then
    perform set_config('response.status', '401', true);   -- status HTTP da resposta (PostgREST)
    return jsonb_build_object('registrada', false,
      'mensagem', 'Chave inválida ou desativada. Gere outra no Cervejômetro e troque no atalho.');
  end if;

  select c.nome, coalesce(nullif(trim(c.apelido), ''), split_part(c.nome, ' ', 1)) into v_nome, v_apelido
    from public.contas c where c.id = v_conta;

  v_nova := v_usado is null or v_usado <= clock_timestamp() - interval '10 seconds';
  if v_nova then
    update public.cervejas_atalho set usado_em = clock_timestamp() where conta_id = v_conta;
    insert into public.cervejas_log (conta_id, nome, ano, delta) values (v_conta, v_nome, v_ano, 1);
  end if;

  select coalesce(sum(l.delta), 0)::int into v_total
    from public.cervejas_log l where l.ano = v_ano and l.conta_id = v_conta;
  return jsonb_build_object(
    'registrada', v_nova,
    'apelido',    v_apelido,
    'total',      v_total,
    'mensagem',   case when v_nova
                    then format('Cerveja registrada, %s! Você tem %s em %s.', v_apelido, v_total, v_ano)
                    else format('Essa já foi registrada agora há pouco. Você tem %s em %s. Para outra, espere 10 segundos.', v_total, v_ano) end);
end;
$$;

-- ------------------------------------------------------------ grants
revoke all on function public.cervejas_atalho_situacao() from public, anon;
grant execute on function public.cervejas_atalho_situacao() to authenticated;
revoke all on function public.cervejas_atalho_gerar() from public, anon;
grant execute on function public.cervejas_atalho_gerar() to authenticated;
revoke all on function public.cervejas_atalho_revogar() from public, anon;
grant execute on function public.cervejas_atalho_revogar() to authenticated;
-- a única função aberta para quem não fez login: quem barra é a chave
revoke all on function public.cerveja_pelo_atalho(text) from public, authenticated;
grant execute on function public.cerveja_pelo_atalho(text) to anon;
