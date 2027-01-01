-- =====================================================================
-- Central GGC — 29. Menu sem calcular o ranking de cervejas
-- menu_painel() chamava cervejas_painel() inteiro (ranking, anos e quem participa) só para pegar
-- o ano e o total. Agora soma direto o total do ano: o contado fora do site + o log.
-- A resposta é a mesma (cervejas_ano, cervejas_total, bolao_aberto) e a tela não muda.
-- Pode rodar de novo sem estragar.
-- =====================================================================

create or replace function public.menu_painel()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_ano int := public.ano_brasilia();
begin
  if public.minha_conta() is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'cervejas_ano',   v_ano,
    'cervejas_total', coalesce((select a.total_externo from public.cervejas_anos a where a.ano = v_ano), 0)
                      + coalesce((select sum(l.delta) from public.cervejas_log l where l.ano = v_ano), 0)::int,
    'bolao_aberto',   public.futebol_aberto()
  );
end;
$$;

revoke all on function public.menu_painel() from public, anon;
grant execute on function public.menu_painel() to authenticated;
