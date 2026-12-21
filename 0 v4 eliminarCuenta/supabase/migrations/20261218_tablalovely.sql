BEGIN;

ALTER TABLE public.tablalovely
  DROP CONSTRAINT tablalovely_pkey;

ALTER TABLE public.tablalovely
  ADD COLUMN id uuid NOT NULL DEFAULT pg_catalog.gen_random_uuid(),
  ADD CONSTRAINT tablalovely_pkey PRIMARY KEY (id);

ALTER TABLE public.tablalovely
  DROP COLUMN "fecha cita",
  ALTER COLUMN "citaDia" TYPE date USING "citaDia"::date,
  ALTER COLUMN "citaTelefono" TYPE text USING "citaTelefono"::text,
  ALTER COLUMN "cuentaNombre" DROP NOT NULL,
  ALTER COLUMN "cuentaEmail" DROP NOT NULL,
  ALTER COLUMN "cuentaTelefono" TYPE text USING "cuentaTelefono"::text,
  ALTER COLUMN "cuentaTelefono" DROP NOT NULL,
  ADD COLUMN "cuentaUsuarioId" uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  ADD COLUMN "citaDuracionMin" integer NOT NULL CHECK ("citaDuracionMin" > 0),
  ADD CONSTRAINT tablalovely_codigo_unique UNIQUE ("citaCodigo");

ALTER TABLE public.tablalovely
  ADD COLUMN "citaPeriodo" tsrange GENERATED ALWAYS AS (
    pg_catalog.tsrange(
      "citaDia" + "citaHora",
      "citaDia" + "citaHora" + "citaDuracionMin" * interval '1 minute',
      '[)'
    )
  ) STORED,
  ADD CONSTRAINT tablalovely_no_solapamiento
    EXCLUDE USING gist ("citaPeriodo" WITH &&);

ALTER TABLE public.tablalovely ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.tablalovely FROM PUBLIC, anon, authenticated;
GRANT SELECT, DELETE ON TABLE public.tablalovely TO authenticated;

CREATE POLICY tablalovely_lectura_cliente_y_dueno
  ON public.tablalovely
  FOR SELECT
  TO authenticated
  USING (
    "cuentaUsuarioId" = (SELECT auth.uid())
    OR (SELECT auth.uid()) = '9f722438-4b18-4e1f-aa61-03533a85f9f8'::uuid
  );

CREATE POLICY tablalovely_cancelacion_dueno
  ON public.tablalovely
  FOR DELETE
  TO authenticated
  USING (
    (SELECT auth.uid()) = '9f722438-4b18-4e1f-aa61-03533a85f9f8'::uuid
  );

CREATE OR REPLACE FUNCTION public.horas_disponibles(
  p_dia date,
  p_servicios text[]
)
RETURNS TABLE(hora time)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
SET row_security = off
AS $function$
DECLARE
  v_duracion integer;
  v_cierre time;
  v_coincidencias integer;
BEGIN
  IF p_dia IS NULL
     OR p_servicios IS NULL
     OR pg_catalog.cardinality(p_servicios) = 0
     OR p_dia < (pg_catalog.now() AT TIME ZONE 'Europe/Madrid')::date
     OR pg_catalog.date_part('isodow', p_dia) = 7 THEN
    RETURN;
  END IF;

  SELECT pg_catalog.count(1)
  INTO v_coincidencias
  FROM pg_catalog.unnest(p_servicios) AS elegido(id)
  JOIN (
    VALUES
      ('s1', 45), ('s2', 30), ('s3', 50), ('s4', 60),
      ('p1', 50), ('p2', 90)
  ) AS servicio(id, minutos) ON servicio.id = elegido.id;

  IF v_coincidencias <> pg_catalog.cardinality(p_servicios)
     OR v_coincidencias <> (
       SELECT pg_catalog.count(DISTINCT elegido.id)
       FROM pg_catalog.unnest(p_servicios) AS elegido(id)
     ) THEN
    RETURN;
  END IF;

  SELECT pg_catalog.sum(servicio.minutos)
  INTO v_duracion
  FROM pg_catalog.unnest(p_servicios) AS elegido(id)
  JOIN (
    VALUES
      ('s1', 45), ('s2', 30), ('s3', 50), ('s4', 60),
      ('p1', 50), ('p2', 90)
  ) AS servicio(id, minutos) ON servicio.id = elegido.id;

  v_cierre := CASE
    WHEN pg_catalog.date_part('isodow', p_dia) = 6 THEN TIME '14:00'
    ELSE TIME '17:00'
  END;

  RETURN QUERY
  SELECT pg_catalog.make_time(slot.hora_entera, 0, 0)
  FROM pg_catalog.generate_series(
    9,
    CASE WHEN pg_catalog.date_part('isodow', p_dia) = 6 THEN 13 ELSE 16 END
  ) AS slot(hora_entera)
  WHERE pg_catalog.make_time(slot.hora_entera, 0, 0)
          + pg_catalog.make_interval(mins => v_duracion) <= v_cierre
    AND NOT EXISTS (
      SELECT 1
      FROM public.tablalovely AS reserva
      WHERE reserva."citaPeriodo" && pg_catalog.tsrange(
        p_dia + pg_catalog.make_time(slot.hora_entera, 0, 0),
        p_dia + pg_catalog.make_time(slot.hora_entera, 0, 0)
          + pg_catalog.make_interval(mins => v_duracion),
        '[)'
      )
    )
  ORDER BY 1;
END;
$function$;

CREATE OR REPLACE FUNCTION public.crear_reserva(
  p_dia date,
  p_hora time,
  p_nombre text,
  p_telefono text,
  p_servicios text[]
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
SET row_security = off
AS $function$
DECLARE
  v_duracion integer;
  v_servicios text;
  v_codigo text;
  v_cierre time;
  v_usuario uuid := auth.uid();
  v_email text;
  v_coincidencias integer;
BEGIN
  IF p_dia IS NULL
     OR p_hora IS NULL
     OR p_nombre IS NULL
     OR pg_catalog.length(pg_catalog.btrim(p_nombre)) = 0
     OR pg_catalog.length(pg_catalog.btrim(p_nombre)) > 100
     OR p_telefono IS NULL
     OR p_telefono !~ '^[0-9]{9,15}$'
     OR p_servicios IS NULL
     OR pg_catalog.cardinality(p_servicios) = 0 THEN
    RAISE EXCEPTION 'Revisa el nombre, teléfono, día, hora y servicios.'
      USING ERRCODE = '22023';
  END IF;

  IF p_dia < (pg_catalog.now() AT TIME ZONE 'Europe/Madrid')::date THEN
    RAISE EXCEPTION 'No se pueden reservar días pasados.'
      USING ERRCODE = '22023';
  END IF;

  IF pg_catalog.date_part('isodow', p_dia) = 7 THEN
    RAISE EXCEPTION 'El salón está cerrado los domingos.'
      USING ERRCODE = '22023';
  END IF;

  IF p_hora < TIME '09:00'
     OR pg_catalog.date_part('minute', p_hora) <> 0
     OR pg_catalog.date_part('second', p_hora) <> 0 THEN
    RAISE EXCEPTION 'La hora debe estar dentro de las horas de apertura.'
      USING ERRCODE = '22023';
  END IF;

  SELECT pg_catalog.count(1)
  INTO v_coincidencias
  FROM pg_catalog.unnest(p_servicios) AS elegido(id)
  JOIN (
    VALUES
      ('s1', 'Corte y peinado', 45),
      ('s2', 'Manicura semipermanente', 30),
      ('s3', 'Cuidado facial', 50),
      ('s4', 'Tintes y mechas', 60),
      ('p1', 'Pack Relax', 50),
      ('p2', 'Pack Radiante', 90)
  ) AS servicio(id, nombre, minutos) ON servicio.id = elegido.id;

  IF v_coincidencias <> pg_catalog.cardinality(p_servicios)
     OR v_coincidencias <> (
       SELECT pg_catalog.count(DISTINCT elegido.id)
       FROM pg_catalog.unnest(p_servicios) AS elegido(id)
     ) THEN
    RAISE EXCEPTION 'La selección contiene servicios no válidos o repetidos.'
      USING ERRCODE = '22023';
  END IF;

  SELECT
    pg_catalog.sum(servicio.minutos),
    pg_catalog.string_agg(servicio.nombre, ', ' ORDER BY elegido.orden)
  INTO v_duracion, v_servicios
  FROM pg_catalog.unnest(p_servicios) WITH ORDINALITY AS elegido(id, orden)
  JOIN (
    VALUES
      ('s1', 'Corte y peinado', 45),
      ('s2', 'Manicura semipermanente', 30),
      ('s3', 'Cuidado facial', 50),
      ('s4', 'Tintes y mechas', 60),
      ('p1', 'Pack Relax', 50),
      ('p2', 'Pack Radiante', 90)
  ) AS servicio(id, nombre, minutos) ON servicio.id = elegido.id;

  v_cierre := CASE
    WHEN pg_catalog.date_part('isodow', p_dia) = 6 THEN TIME '14:00'
    ELSE TIME '17:00'
  END;

  IF p_hora >= v_cierre
     OR p_hora + pg_catalog.make_interval(mins => v_duracion) > v_cierre THEN
    RAISE EXCEPTION 'La cita debe terminar antes del cierre del salón.'
      USING ERRCODE = '22023';
  END IF;

  IF v_usuario IS NOT NULL THEN
    SELECT usuario.email
    INTO v_email
    FROM auth.users AS usuario
    WHERE usuario.id = v_usuario;
  END IF;

  v_codigo := 'LV-' || pg_catalog.upper(
    pg_catalog.substr(
      pg_catalog.replace(pg_catalog.gen_random_uuid()::text, '-', ''),
      1,
      12
    )
  );

  INSERT INTO public.tablalovely (
    "citaNombre",
    "citaTelefono",
    "citaDia",
    "citaHora",
    "citaCodigo",
    "citaServicio",
    "citaDuracionMin",
    "cuentaUsuarioId",
    "cuentaNombre",
    "cuentaEmail",
    "cuentaTelefono"
  )
  VALUES (
    pg_catalog.btrim(p_nombre),
    p_telefono,
    p_dia,
    p_hora,
    v_codigo,
    v_servicios,
    v_duracion,
    v_usuario,
    CASE WHEN v_usuario IS NOT NULL THEN pg_catalog.btrim(p_nombre) END,
    v_email,
    CASE WHEN v_usuario IS NOT NULL THEN p_telefono END
  );

  RETURN v_codigo;
END;
$function$;

REVOKE ALL ON FUNCTION public.horas_disponibles(date, text[]) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.crear_reserva(date, time, text, text, text[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.horas_disponibles(date, text[]) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.crear_reserva(date, time, text, text, text[]) TO anon, authenticated;

COMMIT;
