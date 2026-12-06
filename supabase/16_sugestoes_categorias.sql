-- GGC Awards — 16: sugestões de categorias (idempotente)
-- Qualquer membro manda quantas sugestões quiser; cada envio vira uma linha.
-- O texto é guardado em MAIÚSCULAS (o banco converte e confere), com os espaços normalizados.
-- Como nas cervejas, o nome de quem mandou é copiado na hora: a sugestão continua dizendo
-- quem mandou mesmo se a conta for removida (conta_id vira null).
-- Leitura: o membro vê as próprias; admin e dev veem todas. Escrita só via sugerir_categoria().

-- ------------------------------------------------------------ tabela
create table if not exists public.sugestoes_categorias (
  id         bigint generated always as identity primary key,
  conta_id   uuid references public.contas (id) on delete set null,
  nome       text not null,
  texto      text not null check (texto = upper(texto) and char_length(texto) between 1 and 100),
  criado_em  timestamptz not null default now()
);
create index if not exists sugestoes_categorias_conta on public.sugestoes_categorias (conta_id);

comment on table  public.sugestoes_categorias          is 'Sugestões de categorias do GGC Awards: uma linha por envio';
comment on column public.sugestoes_categorias.conta_id is 'Conta de quem mandou (null se a conta foi removida)';
comment on column public.sugestoes_categorias.nome     is 'Quem mandou: nome da conta copiado na hora do envio';
comment on column public.sugestoes_categorias.texto    is 'Sugestão em MAIÚSCULAS, até 100 caracteres';

-- ------------------------------------------------------------ RLS e grants
alter table public.sugestoes_categorias enable row level security;

drop policy if exists sugestoes_categorias_select on public.sugestoes_categorias;
create policy sugestoes_categorias_select on public.sugestoes_categorias for select to authenticated
  using (conta_id = (select public.minha_conta()) or (select public.e_admin()));

revoke all on public.sugestoes_categorias from anon;
revoke insert, update, delete, truncate, references, trigger
  on public.sugestoes_categorias from authenticated;

-- ------------------------------------------------------------ função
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

  -- espaços, tabs e quebras de linha viram um espaço só; depois tudo maiúsculo
  v_texto := upper(btrim(regexp_replace(coalesce(p_texto, ''), '\s+', ' ', 'g')));
  if v_texto = '' then
    raise exception 'Escreva a sugestão antes de enviar.';
  end if;
  if char_length(v_texto) > 100 then
    raise exception 'A sugestão pode ter até 100 caracteres.';
  end if;

  insert into public.sugestoes_categorias (conta_id, nome, texto)
  values (v_conta, v_nome, v_texto)
  returning id, criado_em into v_id, v_em;

  return jsonb_build_object('id', v_id, 'texto', v_texto, 'criado_em', v_em);
end;
$$;

revoke all on function public.sugerir_categoria(text) from public, anon;
grant execute on function public.sugerir_categoria(text) to authenticated;
