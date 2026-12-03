-- Central GGC — 12: quantidade confirmada de uma vez (idempotente)
-- Na tela, o + e o − só montam a quantidade; o botão Confirmar manda UMA vez para o banco.
-- Cada confirmação vira UMA linha em cervejas_log com a quantidade (ex.: +3, -2).
-- delta passa de ±1 para -50..50 (nunca 0). As linhas antigas (±1) continuam válidas.

alter table public.cervejas_log drop constraint if exists cervejas_log_delta_check;
alter table public.cervejas_log add constraint cervejas_log_delta_check
  check (delta <> 0 and delta between -50 and 50);

comment on column public.cervejas_log.delta is
  'Quantidade confirmada de uma vez: positiva = somou, negativa = tirou (de -50 a 50, nunca 0)';

-- registrar_cerveja(p_delta): grava a quantidade confirmada (uma linha), sempre no ano atual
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
  if p_delta is null or p_delta = 0 or p_delta not between -50 and 50 then
    raise exception 'A quantidade precisa ser de -50 a 50, sem ser zero.';
  end if;

  -- uma confirmação por vez por membro: duas retiradas ao mesmo tempo não deixam a contagem negativa
  perform pg_advisory_xact_lock(hashtextextended('cerveja:' || v_conta::text, 0));

  if p_delta < 0 then
    select coalesce(sum(l.delta), 0) into v_meu
      from public.cervejas_log l where l.ano = v_ano and l.conta_id = v_conta;
    if v_meu + p_delta < 0 then
      raise exception 'Você tem % em % e não dá para tirar %.', v_meu, v_ano, -p_delta;
    end if;
  end if;

  insert into public.cervejas_log (conta_id, nome, ano, delta) values (v_conta, v_nome, v_ano, p_delta);
  return public.cervejas_painel(v_ano);
end;
$$;

revoke all on function public.registrar_cerveja(int) from public, anon;
grant execute on function public.registrar_cerveja(int) to authenticated;
