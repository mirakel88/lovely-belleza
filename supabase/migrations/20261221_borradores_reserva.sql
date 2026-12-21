BEGIN;

CREATE TABLE public.borradores_reserva (
  token uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  servicios text[] NOT NULL DEFAULT ARRAY[]::text[],
  "citaDia" date,
  "citaHora" time,
  nombre text,
  telefono text,
  actualizado_en timestamptz NOT NULL DEFAULT pg_catalog.now(),
  expira_en timestamptz NOT NULL DEFAULT (pg_catalog.now() + interval '30 days')
);

CREATE INDEX borradores_reserva_expira_idx
  ON public.borradores_reserva (expira_en);

ALTER TABLE public.borradores_reserva ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.borradores_reserva FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.crear_borrador_reserva()
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
SET row_security = off
AS $function$
DECLARE
  v_token uuid;
BEGIN
  DELETE FROM public.borradores_reserva
  WHERE expira_en <= pg_catalog.now();

  INSERT INTO public.borradores_reserva DEFAULT VALUES
  RETURNING token INTO v_token;
  RETURN v_token;
END;
$function$;

CREATE OR REPLACE FUNCTION public.obtener_borrador_reserva(p_token uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
SET row_security = off
AS $function$
DECLARE
  v_borrador jsonb;
BEGIN
  DELETE FROM public.borradores_reserva
  WHERE token = p_token
    AND expira_en <= pg_catalog.now();

  SELECT pg_catalog.jsonb_build_object(
    'servicios', borrador.servicios,
    'fecha', pg_catalog.to_char(borrador."citaDia", 'YYYY-MM-DD'),
    'hora', pg_catalog.to_char(borrador."citaHora", 'HH24:MI'),
    'nombre', borrador.nombre,
    'telefono', borrador.telefono
  )
  INTO v_borrador
  FROM public.borradores_reserva AS borrador
  WHERE borrador.token = p_token
    AND borrador.expira_en > pg_catalog.now();

  RETURN v_borrador;
END;
$function$;

CREATE OR REPLACE FUNCTION public.guardar_borrador_reserva(
  p_token uuid,
  p_servicios text[],
  p_dia date,
  p_hora time,
  p_nombre text,
  p_telefono text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
SET row_security = off
AS $function$
DECLARE
  v_validos integer;
  v_unicos integer;
  v_nombre text := NULLIF(pg_catalog.btrim(p_nombre), '');
  v_telefono text := NULLIF(pg_catalog.btrim(p_telefono), '');
BEGIN
  IF p_token IS NULL
     OR p_servicios IS NULL
     OR (p_dia IS NULL AND p_hora IS NOT NULL) THEN
    RAISE EXCEPTION 'El borrador no tiene un formato válido.'
      USING ERRCODE = '22023';
  END IF;

  SELECT pg_catalog.count(1), pg_catalog.count(DISTINCT elegido.id)
  INTO v_validos, v_unicos
  FROM pg_catalog.unnest(p_servicios) AS elegido(id)
  JOIN (VALUES ('s1'), ('s2'), ('s3'), ('s4'), ('p1'), ('p2'))
    AS servicio(id) ON servicio.id = elegido.id;

  IF v_validos <> pg_catalog.cardinality(p_servicios)
     OR v_unicos <> pg_catalog.cardinality(p_servicios) THEN
    RAISE EXCEPTION 'La selección contiene servicios no válidos o repetidos.'
      USING ERRCODE = '22023';
  END IF;

  IF (v_nombre IS NOT NULL AND pg_catalog.length(v_nombre) > 100)
     OR (v_telefono IS NOT NULL AND v_telefono !~ '^[0-9]{1,15}$') THEN
    RAISE EXCEPTION 'El nombre o el teléfono no tienen un formato válido.'
      USING ERRCODE = '22023';
  END IF;

  UPDATE public.borradores_reserva
  SET servicios = p_servicios,
      "citaDia" = p_dia,
      "citaHora" = p_hora,
      nombre = v_nombre,
      telefono = v_telefono,
      actualizado_en = pg_catalog.now(),
      expira_en = pg_catalog.now() + interval '30 days'
  WHERE token = p_token
    AND expira_en > pg_catalog.now();

  IF NOT FOUND THEN
    RAISE EXCEPTION 'El borrador ha caducado o ya no existe. Inicia una reserva nueva.'
      USING ERRCODE = 'P0002';
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.limpiar_borrador_reserva(p_token uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
SET row_security = off
AS $function$
BEGIN
  IF p_token IS NOT NULL THEN
    DELETE FROM public.borradores_reserva
    WHERE token = p_token;
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.crear_reserva_con_borrador(
  p_dia date,
  p_hora time,
  p_nombre text,
  p_telefono text,
  p_servicios text[],
  p_token_borrador uuid
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
SET row_security = off
AS $function$
DECLARE
  v_codigo text;
BEGIN
  v_codigo := public.crear_reserva(
    p_dia,
    p_hora,
    p_nombre,
    p_telefono,
    p_servicios
  );
  DELETE FROM public.borradores_reserva
  WHERE token = p_token_borrador;
  RETURN v_codigo;
END;
$function$;

REVOKE ALL ON FUNCTION public.crear_borrador_reserva() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.obtener_borrador_reserva(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.guardar_borrador_reserva(uuid, text[], date, time, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.limpiar_borrador_reserva(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.crear_reserva_con_borrador(date, time, text, text, text[], uuid) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.crear_borrador_reserva() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.obtener_borrador_reserva(uuid) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.guardar_borrador_reserva(uuid, text[], date, time, text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.limpiar_borrador_reserva(uuid) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.crear_reserva_con_borrador(date, time, text, text, text[], uuid) TO anon, authenticated;

CREATE EXTENSION IF NOT EXISTS pg_cron;

SELECT cron.schedule(
  'lovely-limpiar-borradores-reserva',
  '17 3 * * *',
  'DELETE FROM public.borradores_reserva WHERE expira_en <= now()'
);

COMMIT;
