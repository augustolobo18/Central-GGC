-- Central GGC — 11: o log de cervejas diz QUEM registrou (idempotente)
-- Diferente dos votos do Awards (anônimos de propósito), o contador de cervejas é explícito:
-- cada linha de cervejas_log guarda o nome de quem apertou + ou -, copiado da conta na hora.
-- A cópia mantém o log legível mesmo se a conta for removida (conta_id vira null).

alter table public.cervejas_log add column if not exists nome text;

-- linhas antigas: nome atual da conta
update public.cervejas_log l
   set nome = c.nome
  from public.contas c
 where c.id = l.conta_id and l.nome is null;
update public.cervejas_log set nome = '(conta removida)' where nome is null;

alter table public.cervejas_log alter column nome set not null;

comment on column public.cervejas_log.conta_id is 'Conta de quem registrou (null se a conta foi removida)';
comment on column public.cervejas_log.nome     is 'Quem registrou: nome da conta copiado na hora do registro';
comment on column public.cervejas_log.delta    is '+1 = somou uma cerveja, -1 = tirou uma';

-- registrar_cerveja() passa a gravar o nome
create or replace function public.registrar_cerveja(p_delta int)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_conta uuid;
  v_nome  text;
  v_ano   int := public.cerveja_ano_atual();
  v_meu   int;
begin
  select c.id, c.nome into v_conta, v_nome from public.contas c where c.user_id = auth.uid();
  if v_conta is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;
  if p_delta is null or p_delta not in (1, -1) then
    raise exception 'Só dá para somar ou tirar uma cerveja por vez.';
  end if;

  -- um registro por vez por membro: dois "-" ao mesmo tempo não deixam a contagem negativa
  perform pg_advisory_xact_lock(hashtextextended('cerveja:' || v_conta::text, 0));

  if p_delta = -1 then
    select coalesce(sum(l.delta), 0) into v_meu
      from public.cervejas_log l where l.ano = v_ano and l.conta_id = v_conta;
    if v_meu <= 0 then
      raise exception 'Você não tem cerveja em % para tirar.', v_ano;
    end if;
  end if;

  insert into public.cervejas_log (conta_id, nome, ano, delta) values (v_conta, v_nome, v_ano, p_delta);
  return public.cervejas_painel(v_ano);
end;
$$;

revoke all on function public.registrar_cerveja(int) from public, anon;
grant execute on function public.registrar_cerveja(int) to authenticated;
