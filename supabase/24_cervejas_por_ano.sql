-- Central GGC — 24: total de cervejas de cada ano, para as canecas "Ano a ano" (idempotente)
-- cervejas_por_ano() devolve [{ano, total}], do ano mais antigo para o atual (que vem mesmo zerado).
-- Total = o que foi contado fora do site (cervejas_anos) + o que foi registrado aqui (cervejas_log).
-- Fica fora do cervejas_painel() de propósito: soma o log inteiro, e o painel roda toda vez que o menu
-- ou o Cervejômetro abrem (ver 15). A tela só chama esta função quando a pessoa abre "Outros anos".

create or replace function public.cervejas_por_ano()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if public.minha_conta() is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;

  return (
    select jsonb_agg(jsonb_build_object('ano', t.ano, 'total', t.total) order by t.ano)
      from (select u.ano, sum(u.n)::int as total
              from (select a.ano, a.total_externo as n from public.cervejas_anos a
                    union all
                    select l.ano, l.delta from public.cervejas_log l
                    union all
                    select public.ano_brasilia(), 0) u
             group by u.ano) t);
end $$;

revoke execute on function public.cervejas_por_ano() from public, anon;
grant  execute on function public.cervejas_por_ano() to authenticated;
