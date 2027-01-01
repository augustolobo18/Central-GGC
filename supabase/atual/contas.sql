-- Central GGC — retrato do banco: contas e funções comuns (gerado em 2027-01-01 por supabase/atual/gerar.sql)
-- NÃO RODE ESTE ARQUIVO. É só para ler como o banco está agora. Mudança no banco é migração
-- numerada em supabase/ (NN_nome.sql); depois de aplicar, gere este retrato de novo.

-- =============================== tabelas ===============================

create table public.contas (
  id uuid default gen_random_uuid() not null,
  email text not null,
  nome text not null,
  apelido text,
  numero text,
  foto_url text,
  role text default 'votante'::text not null,
  user_id uuid,
  criado_em timestamp with time zone default now() not null,
  constraint contas_pkey PRIMARY KEY (id),
  constraint contas_email_key UNIQUE (email),
  constraint contas_numero_key UNIQUE (numero),
  constraint contas_user_id_key UNIQUE (user_id),
  constraint contas_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE SET NULL,
  constraint contas_email_check CHECK ((email = lower(email))),
  constraint contas_numero_check CHECK ((numero ~ '^\d{2}$'::text)),
  constraint contas_role_check CHECK ((role = ANY (ARRAY['votante'::text, 'admin'::text, 'dev'::text])))
);
alter table public.contas enable row level security;
grant delete, insert, maintain, select, update on public.contas to authenticated;
create policy contas_delete on public.contas for delete to authenticated
  using (( SELECT e_admin() AS e_admin));
create policy contas_hook_auth on public.contas for select to supabase_auth_admin
  using (true);
create policy contas_insert on public.contas for insert to authenticated
  with check (( SELECT e_admin() AS e_admin));
create policy contas_select on public.contas for select to authenticated
  using (((user_id = ( SELECT auth.uid() AS uid)) OR ( SELECT e_admin() AS e_admin)));
create policy contas_update on public.contas for update to authenticated
  using (( SELECT e_admin() AS e_admin))
  with check (( SELECT e_admin() AS e_admin));
CREATE TRIGGER proteger_contas BEFORE INSERT OR DELETE OR UPDATE ON public.contas FOR EACH ROW EXECUTE FUNCTION proteger_contas();

-- =============================== funções ================================

CREATE OR REPLACE FUNCTION public.ano_brasilia()
 RETURNS integer
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select extract(year from public.hoje_brasilia())::int
$function$;
-- execute: só o próprio banco e o service role (nada para anon/authenticated)

CREATE OR REPLACE FUNCTION public.e_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(public.minha_role() in ('admin', 'dev'), false)
$function$;
grant execute on function public.e_admin() to authenticated;

CREATE OR REPLACE FUNCTION public.hoje_brasilia()
 RETURNS date
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select (now() at time zone 'America/Sao_Paulo')::date
$function$;
-- execute: só o próprio banco e o service role (nada para anon/authenticated)

CREATE OR REPLACE FUNCTION public.hook_so_convidados(event jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if exists (
    select 1 from public.contas
     where email = lower(event -> 'user' ->> 'email')
  ) then
    return '{}'::jsonb;
  end if;
  return jsonb_build_object('error', jsonb_build_object(
    'http_code', 403,
    'message', 'Esse e-mail não está na lista'
  ));
end;
$function$;
-- execute: só o próprio banco e o service role (nada para anon/authenticated)

CREATE OR REPLACE FUNCTION public.ligar_conta()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  update public.contas set user_id = new.id
   where email = lower(new.email) and user_id is null;
  return new;
end;
$function$;
-- execute: só o próprio banco e o service role (nada para anon/authenticated)

CREATE OR REPLACE FUNCTION public.menu_painel()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$;
grant execute on function public.menu_painel() to authenticated;

CREATE OR REPLACE FUNCTION public.minha_conta()
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select id from public.contas where user_id = auth.uid()
$function$;
grant execute on function public.minha_conta() to authenticated;

CREATE OR REPLACE FUNCTION public.minha_role()
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select role from public.contas where user_id = auth.uid()
$function$;
grant execute on function public.minha_role() to authenticated;

CREATE OR REPLACE FUNCTION public.proteger_contas()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid     uuid := auth.uid();
  v_status  text;
  v_outros  int;
  v_dev     boolean;
begin
  if v_uid is null or current_setting('ggc.troca_automatica', true) = 'on' then
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  select status into v_status from public.eleicao where id = 1;
  v_dev := public.minha_role() = 'dev';
  if tg_op = 'INSERT' then
    if new.role = 'dev' then
      raise exception 'Não é possível criar um dev pela aplicação';
    end if;
    if new.role = 'admin' and not v_dev then
      raise exception 'Só o dev define o admin. O admin muda sozinho a cada ano.';
    end if;
    if new.user_id is not null then
      raise exception 'user_id é preenchido só no cadastro da pessoa';
    end if;
    return new;
  elsif tg_op = 'UPDATE' then
    if new.user_id is distinct from old.user_id then
      raise exception 'user_id não pode ser alterado';
    end if;
    if old.user_id is not null and new.email is distinct from old.email then
      raise exception 'O e-mail de uma conta ativa não pode ser alterado';
    end if;
    if new.role is distinct from old.role then
      if old.role = 'dev' or new.role = 'dev' then
        raise exception 'O papel dev não pode ser alterado pela aplicação';
      end if;
      if not v_dev then
        raise exception 'Só o dev define o admin. O admin muda sozinho a cada ano.';
      end if;
      if old.user_id = v_uid then
        raise exception 'Você não pode mudar o próprio papel';
      end if;
      if old.role = 'admin' then
        select count(*) into v_outros from public.contas
         where role in ('admin', 'dev') and id <> old.id;
        if v_outros = 0 then
          raise exception 'Não é possível rebaixar o último admin';
        end if;
      end if;
    end if;
    if v_status = 'aberta' and new.numero is distinct from old.numero then
      raise exception 'Não é possível mudar o número com a votação aberta';
    end if;
    return new;
  else
    if old.role = 'dev' then
      raise exception 'Não é possível remover um dev pela aplicação';
    end if;
    if old.user_id = v_uid then
      raise exception 'Você não pode remover a si mesmo';
    end if;
    if old.role = 'admin' then
      select count(*) into v_outros from public.contas
       where role in ('admin', 'dev') and id <> old.id;
      if v_outros = 0 then
        raise exception 'Não é possível remover o último admin';
      end if;
    end if;
    if v_status = 'aberta' then
      raise exception 'Não é possível remover participantes com a votação aberta';
    end if;
    return old;
  end if;
end;
$function$;
-- execute: só o próprio banco e o service role (nada para anon/authenticated)

CREATE OR REPLACE FUNCTION public.remover_conta(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user uuid;
begin
  if not public.e_admin() then
    raise exception 'Apenas admin' using errcode = '42501';
  end if;
  select user_id into v_user from public.contas where id = p_id;
  if not found then
    raise exception 'Participante não encontrado';
  end if;
  delete from public.contas where id = p_id;
  if v_user is not null then
    delete from auth.users where id = v_user;
  end if;
end;
$function$;
grant execute on function public.remover_conta(p_id uuid) to authenticated;

-- ======================= fora do schema public =========================

CREATE TRIGGER ligar_conta AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION ligar_conta();

-- bucket do Storage: fotos (public = t, limite = 5242880 bytes, tipos = {image/*})

create policy fotos_admin_delete on storage.objects for delete to authenticated
  using (((bucket_id = 'fotos'::text) AND ( SELECT e_admin() AS e_admin)));

create policy fotos_admin_insert on storage.objects for insert to authenticated
  with check (((bucket_id = 'fotos'::text) AND ( SELECT e_admin() AS e_admin)));

create policy fotos_admin_select on storage.objects for select to authenticated
  using (((bucket_id = 'fotos'::text) AND ( SELECT e_admin() AS e_admin)));

create policy fotos_admin_update on storage.objects for update to authenticated
  using (((bucket_id = 'fotos'::text) AND ( SELECT e_admin() AS e_admin)))
  with check (((bucket_id = 'fotos'::text) AND ( SELECT e_admin() AS e_admin)));
