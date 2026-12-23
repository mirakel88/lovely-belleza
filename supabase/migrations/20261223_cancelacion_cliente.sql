BEGIN;

DROP POLICY IF EXISTS tablalovely_cancelacion_dueno
  ON public.tablalovely;

CREATE POLICY tablalovely_cancelacion_dueno
  ON public.tablalovely
  FOR DELETE
  TO authenticated
  USING (
    (SELECT auth.uid()) = '9f722438-4b18-4e1f-aa61-03533a85f9f8'::uuid
    OR (
      "cuentaUsuarioId" = (SELECT auth.uid())
      AND "citaDia" >= (pg_catalog.now() AT TIME ZONE 'Europe/Madrid')::date + 2
    )
  );

COMMIT;
