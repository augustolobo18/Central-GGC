-- GGC Awards — 17: sugestões visíveis para todos + editar e apagar as próprias (idempotente)
-- Todo membro (votante, admin ou dev) vê todas as sugestões, com quem mandou, como o admin vê.
-- Votante e admin editam ou apagam só as próprias; as dos outros são só leitura.
-- O dev edita e apaga qualquer uma.
--
-- A lista sai por listar_sugestoes() (security definer) porque o RLS de contas não deixa o
-- votante ler a conta dos outros: a função devolve só os campos públicos do autor (nome, apelido,
-- número e foto, os mesmos que a urna e o ranking de cervejas já mostram).
-- A tabela continua fechada para escrita direta: tudo passa pelas funções, que normalizam o texto.

-- ------------------------------------------------------------ coluna nova
alter table public.sugestoes_categorias add column if not exists editado_em timestamptz;
comment on column public.sugestoes_categorias.editado_em is 'Última edição pelo autor (null se nunca foi editada)';

-- ------------------------------------------------------------ normalização (uso interno)
create or replace function public.normalizar_sugestao(p_texto text)
returns text language plpgsql immutable set search_path = '' as $$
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
$$;

revoke all on function public.normalizar_sugestao(text) from public, anon, authenticated;

-- ------------------------------------------------------------ enviar (mesmo contrato do 16)
create or replace function public.sugerir_categoria(p_texto text)
returns jsonb language plpgsql security definer set search_path = '' as $$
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
$$;

revoke all on function public.sugerir_categoria(text) from public, anon;
grant execute on function public.sugerir_categoria(text) to authenticated;

-- ------------------------------------------------------------ listar todas
-- pode_mexer: a pessoa pode editar e apagar (é dela, ou ela é dev)
drop function if exists public.listar_sugestoes();
create function public.listar_sugestoes()
returns table (id bigint, texto text, criado_em timestamptz, editado_em timestamptz, minha boolean, pode_mexer boolean,
               conta_id uuid, nome text, apelido text, numero text, foto_url text)
language sql stable security definer set search_path = '' as $$
  select s.id, s.texto, s.criado_em, s.editado_em,
         s.conta_id is not null and s.conta_id = public.minha_conta(),
         (s.conta_id is not null and s.conta_id = public.minha_conta()) or public.minha_role() = 'dev',
         s.conta_id, coalesce(c.nome, s.nome), c.apelido, c.numero, c.foto_url
    from public.sugestoes_categorias s
    left join public.contas c on c.id = s.conta_id
   where public.minha_conta() is not null
   order by s.criado_em desc, s.id desc
$$;

revoke all on function public.listar_sugestoes() from public, anon;
grant execute on function public.listar_sugestoes() to authenticated;

-- ------------------------------------------------------------ editar (a própria; dev, qualquer uma)
create or replace function public.editar_sugestao(p_id bigint, p_texto text)
returns jsonb language plpgsql security definer set search_path = '' as $$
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
$$;

revoke all on function public.editar_sugestao(bigint, text) from public, anon;
grant execute on function public.editar_sugestao(bigint, text) to authenticated;

-- ------------------------------------------------------------ apagar (a própria; dev, qualquer uma)
create or replace function public.apagar_sugestao(p_id bigint)
returns void language plpgsql security definer set search_path = '' as $$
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
$$;

revoke all on function public.apagar_sugestao(bigint) from public, anon;
grant execute on function public.apagar_sugestao(bigint) to authenticated;
