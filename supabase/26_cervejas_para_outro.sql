-- Central GGC — 26: cerveja para outra pessoa (idempotente)
--   cervejas_membros()               lista para escolher a pessoa (a tela só chama quando abre a lista)
--   cervejas_adicionar_para(c, n)    grava n cervejas para a conta c, como se ela tivesse registrado.
--                                    Só soma: tirar continua sendo só da própria pessoa (registrar_cerveja).

create or replace function public.cervejas_membros()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_conta uuid := public.minha_conta();
begin
  if v_conta is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;
  return (
    select jsonb_agg(jsonb_build_object(
             'conta_id', c.id, 'nome', c.nome, 'apelido', c.apelido, 'foto_url', c.foto_url, 'eu', c.id = v_conta)
             order by lower(coalesce(c.apelido, c.nome)))
      from public.contas c);
end;
$$;

create or replace function public.cervejas_adicionar_para(p_conta uuid, p_quantidade int)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_nome text;
  v_ano  int := public.ano_brasilia();
begin
  if public.minha_conta() is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;
  if p_quantidade is null or p_quantidade not between 1 and 50 then
    raise exception 'Para outra pessoa, a quantidade precisa ser de 1 a 50.';
  end if;
  select c.nome into v_nome from public.contas c where c.id = p_conta;
  if not found then
    raise exception 'Essa pessoa não está mais no GGC.';
  end if;

  insert into public.cervejas_log (conta_id, nome, ano, delta) values (p_conta, v_nome, v_ano, p_quantidade);
  return public.cervejas_painel(v_ano);
end;
$$;

-- ------------------------------------------------------------ grants
revoke all on function public.cervejas_membros() from public, anon;
grant execute on function public.cervejas_membros() to authenticated;
revoke all on function public.cervejas_adicionar_para(uuid, int) from public, anon;
grant execute on function public.cervejas_adicionar_para(uuid, int) to authenticated;
