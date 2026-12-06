--
-- PostgreSQL database dump
--

\restrict jg0KiC6JzhHDWgVEiPPIxHcxlWQvAA4IdpkoTcKCWZzTXsRn79UvqiTazaidHkq

-- Dumped from database version 18.6
-- Dumped by pg_dump version 18.6

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

DROP DATABASE IF EXISTS italika_cesit;
--
-- Name: italika_cesit; Type: DATABASE; Schema: -; Owner: postgres
--

CREATE DATABASE italika_cesit WITH TEMPLATE = template0 ENCODING = 'UTF8' LOCALE_PROVIDER = libc LOCALE = 'Spanish_Latin America.1252';


ALTER DATABASE italika_cesit OWNER TO postgres;

\unrestrict jg0KiC6JzhHDWgVEiPPIxHcxlWQvAA4IdpkoTcKCWZzTXsRn79UvqiTazaidHkq
\connect italika_cesit
\restrict jg0KiC6JzhHDWgVEiPPIxHcxlWQvAA4IdpkoTcKCWZzTXsRn79UvqiTazaidHkq

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: proyecto; Type: SCHEMA; Schema: -; Owner: postgres
--

CREATE SCHEMA proyecto;


ALTER SCHEMA proyecto OWNER TO postgres;

--
-- Name: fn_aplicar_compra_inventario(); Type: FUNCTION; Schema: proyecto; Owner: postgres
--

CREATE FUNCTION proyecto.fn_aplicar_compra_inventario() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    r RECORD;
BEGIN
    IF OLD.estado = 'BORRADOR'
       AND NEW.estado = 'RECIBIDA' THEN

        IF NOT EXISTS (
            SELECT 1
            FROM proyecto.detalle_compra dc
            WHERE dc.compra_id = NEW.compra_id
        ) THEN
            RAISE EXCEPTION
                'La compra % no tiene detalles.',
                NEW.compra_id;
        END IF;

        FOR r IN
            SELECT dc.articulo_id,
                   SUM(dc.cantidad)::INTEGER AS cantidad,
                   SUM(dc.cantidad * dc.costo_unitario)
                       / NULLIF(SUM(dc.cantidad), 0) AS costo_unitario
            FROM proyecto.detalle_compra dc
            WHERE dc.compra_id = NEW.compra_id
            GROUP BY dc.articulo_id
            ORDER BY dc.articulo_id
        LOOP

            UPDATE proyecto.articulos
            SET existencia = existencia + r.cantidad,
                costo_referencia = r.costo_unitario
            WHERE articulo_id = r.articulo_id;

            IF NOT FOUND THEN
                RAISE EXCEPTION
                    'No existe el artículo %.',
                    r.articulo_id;
            END IF;

            INSERT INTO proyecto.movimientos_inventario
                (articulo_id, tipo, cantidad, compra_id, observaciones)
            VALUES
                (
                    r.articulo_id,
                    'ENTRADA_COMPRA',
                    r.cantidad,
                    NEW.compra_id,
                    'Entrada automática por recepción de compra'
                );

            UPDATE proyecto.proveedor_articulo
            SET costo_ultima_compra = r.costo_unitario
            WHERE proveedor_id = NEW.proveedor_id
              AND articulo_id = r.articulo_id;

        END LOOP;

    ELSIF OLD.estado = 'RECIBIDA'
          AND NEW.estado = 'CANCELADA' THEN

        RAISE EXCEPTION
            'No se puede cancelar una compra recibida sin gestionar una devolución.';

    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION proyecto.fn_aplicar_compra_inventario() OWNER TO postgres;

--
-- Name: fn_aplicar_venta_inventario(); Type: FUNCTION; Schema: proyecto; Owner: postgres
--

CREATE FUNCTION proyecto.fn_aplicar_venta_inventario() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    r RECORD;
    v_existencia INTEGER;
BEGIN
    IF OLD.estado = 'BORRADOR'
       AND NEW.estado = 'CONFIRMADA' THEN

        IF NOT EXISTS (
            SELECT 1
            FROM proyecto.detalle_venta dv
            WHERE dv.venta_id = NEW.venta_id
        ) THEN
            RAISE EXCEPTION
                'La venta % no tiene detalles.',
                NEW.venta_id;
        END IF;

        -- Validar las cantidades totales por artículo.
        FOR r IN
            SELECT dv.articulo_id,
                   SUM(dv.cantidad)::INTEGER AS cantidad
            FROM proyecto.detalle_venta dv
            WHERE dv.venta_id = NEW.venta_id
            GROUP BY dv.articulo_id
            ORDER BY dv.articulo_id
        LOOP

            SELECT a.existencia
            INTO v_existencia
            FROM proyecto.articulos a
            WHERE a.articulo_id = r.articulo_id
            FOR UPDATE;

            IF NOT FOUND OR v_existencia IS NULL
               OR v_existencia < r.cantidad THEN

                RAISE EXCEPTION
                    'Stock insuficiente para artículo %. Disponible: %, solicitado: %.',
                    r.articulo_id,
                    COALESCE(v_existencia, 0),
                    r.cantidad;

            END IF;

        END LOOP;

        -- Descontar existencias una sola vez por artículo.
        FOR r IN
            SELECT dv.articulo_id,
                   SUM(dv.cantidad)::INTEGER AS cantidad
            FROM proyecto.detalle_venta dv
            WHERE dv.venta_id = NEW.venta_id
            GROUP BY dv.articulo_id
            ORDER BY dv.articulo_id
        LOOP

            UPDATE proyecto.articulos
            SET existencia = existencia - r.cantidad
            WHERE articulo_id = r.articulo_id;

        END LOOP;

        -- Registrar cada línea del detalle como movimiento.
        INSERT INTO proyecto.movimientos_inventario
            (articulo_id, tipo, cantidad, venta_id, observaciones)
        SELECT
            dv.articulo_id,
            'SALIDA_VENTA',
            dv.cantidad,
            NEW.venta_id,
            'Salida automática por confirmación de venta'
        FROM proyecto.detalle_venta dv
        WHERE dv.venta_id = NEW.venta_id;

    ELSIF OLD.estado = 'CONFIRMADA'
          AND NEW.estado = 'CANCELADA' THEN

        RAISE EXCEPTION
            'No se puede cancelar una venta confirmada sin gestionar una devolución.';

    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION proyecto.fn_aplicar_venta_inventario() OWNER TO postgres;

--
-- Name: fn_recalcular_total_compra(); Type: FUNCTION; Schema: proyecto; Owner: postgres
--

CREATE FUNCTION proyecto.fn_recalcular_total_compra() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN

        UPDATE proyecto.compras
        SET total = COALESCE(
            (
                SELECT SUM(dc.cantidad * dc.costo_unitario)
                FROM proyecto.detalle_compra dc
                WHERE dc.compra_id = OLD.compra_id
            ), 0
        )
        WHERE compra_id = OLD.compra_id
          AND estado = 'BORRADOR';

        RETURN OLD;

    ELSIF TG_OP = 'UPDATE' THEN

        -- Recalcular la compra anterior si cambia su identificador.
        IF OLD.compra_id IS DISTINCT FROM NEW.compra_id THEN
            UPDATE proyecto.compras
            SET total = COALESCE(
                (
                    SELECT SUM(dc.cantidad * dc.costo_unitario)
                    FROM proyecto.detalle_compra dc
                    WHERE dc.compra_id = OLD.compra_id
                ), 0
            )
            WHERE compra_id = OLD.compra_id
              AND estado = 'BORRADOR';
        END IF;

        UPDATE proyecto.compras
        SET total = COALESCE(
            (
                SELECT SUM(dc.cantidad * dc.costo_unitario)
                FROM proyecto.detalle_compra dc
                WHERE dc.compra_id = NEW.compra_id
            ), 0
        )
        WHERE compra_id = NEW.compra_id
          AND estado = 'BORRADOR';

        RETURN NEW;

    ELSE

        UPDATE proyecto.compras
        SET total = COALESCE(
            (
                SELECT SUM(dc.cantidad * dc.costo_unitario)
                FROM proyecto.detalle_compra dc
                WHERE dc.compra_id = NEW.compra_id
            ), 0
        )
        WHERE compra_id = NEW.compra_id
          AND estado = 'BORRADOR';

        RETURN NEW;

    END IF;
END;
$$;


ALTER FUNCTION proyecto.fn_recalcular_total_compra() OWNER TO postgres;

--
-- Name: fn_recalcular_total_venta(); Type: FUNCTION; Schema: proyecto; Owner: postgres
--

CREATE FUNCTION proyecto.fn_recalcular_total_venta() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN

        UPDATE proyecto.ventas
        SET total = COALESCE(
            (
                SELECT SUM(dv.cantidad * dv.precio_unitario)
                FROM proyecto.detalle_venta dv
                WHERE dv.venta_id = OLD.venta_id
            ), 0
        )
        WHERE venta_id = OLD.venta_id
          AND estado = 'BORRADOR';

        RETURN OLD;

    ELSIF TG_OP = 'UPDATE' THEN

        IF OLD.venta_id IS DISTINCT FROM NEW.venta_id THEN
            UPDATE proyecto.ventas
            SET total = COALESCE(
                (
                    SELECT SUM(dv.cantidad * dv.precio_unitario)
                    FROM proyecto.detalle_venta dv
                    WHERE dv.venta_id = OLD.venta_id
                ), 0
            )
            WHERE venta_id = OLD.venta_id
              AND estado = 'BORRADOR';
        END IF;

        UPDATE proyecto.ventas
        SET total = COALESCE(
            (
                SELECT SUM(dv.cantidad * dv.precio_unitario)
                FROM proyecto.detalle_venta dv
                WHERE dv.venta_id = NEW.venta_id
            ), 0
        )
        WHERE venta_id = NEW.venta_id
          AND estado = 'BORRADOR';

        RETURN NEW;

    ELSE

        UPDATE proyecto.ventas
        SET total = COALESCE(
            (
                SELECT SUM(dv.cantidad * dv.precio_unitario)
                FROM proyecto.detalle_venta dv
                WHERE dv.venta_id = NEW.venta_id
            ), 0
        )
        WHERE venta_id = NEW.venta_id
          AND estado = 'BORRADOR';

        RETURN NEW;

    END IF;
END;
$$;


ALTER FUNCTION proyecto.fn_recalcular_total_venta() OWNER TO postgres;

--
-- Name: fn_validar_detalle_compra_borrador(); Type: FUNCTION; Schema: proyecto; Owner: postgres
--

CREATE FUNCTION proyecto.fn_validar_detalle_compra_borrador() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_estado VARCHAR(20);
BEGIN
    IF TG_OP = 'INSERT' THEN

        SELECT c.estado
        INTO v_estado
        FROM proyecto.compras c
        WHERE c.compra_id = NEW.compra_id
        FOR UPDATE;

        IF NOT FOUND THEN
            RAISE EXCEPTION
                'No existe la compra %.', NEW.compra_id;
        END IF;

        IF v_estado <> 'BORRADOR' THEN
            RAISE EXCEPTION
                'La compra % no está en BORRADOR.',
                NEW.compra_id;
        END IF;

        RETURN NEW;

    ELSIF TG_OP = 'DELETE' THEN

        SELECT c.estado
        INTO v_estado
        FROM proyecto.compras c
        WHERE c.compra_id = OLD.compra_id
        FOR UPDATE;

        IF NOT FOUND OR v_estado <> 'BORRADOR' THEN
            RAISE EXCEPTION
                'Solo se pueden eliminar detalles de compras en BORRADOR.';
        END IF;

        RETURN OLD;

    ELSE

        -- Validar la compra anterior.
        SELECT c.estado
        INTO v_estado
        FROM proyecto.compras c
        WHERE c.compra_id = OLD.compra_id
        FOR UPDATE;

        IF NOT FOUND OR v_estado <> 'BORRADOR' THEN
            RAISE EXCEPTION
                'La compra anterior debe estar en BORRADOR.';
        END IF;

        -- Si se mueve el detalle a otra compra, validar la nueva.
        IF OLD.compra_id IS DISTINCT FROM NEW.compra_id THEN

            SELECT c.estado
            INTO v_estado
            FROM proyecto.compras c
            WHERE c.compra_id = NEW.compra_id
            FOR UPDATE;

            IF NOT FOUND OR v_estado <> 'BORRADOR' THEN
                RAISE EXCEPTION
                    'La nueva compra debe existir y estar en BORRADOR.';
            END IF;

        END IF;

        RETURN NEW;

    END IF;
END;
$$;


ALTER FUNCTION proyecto.fn_validar_detalle_compra_borrador() OWNER TO postgres;

--
-- Name: fn_validar_detalle_venta_borrador(); Type: FUNCTION; Schema: proyecto; Owner: postgres
--

CREATE FUNCTION proyecto.fn_validar_detalle_venta_borrador() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_estado VARCHAR(20);
BEGIN
    IF TG_OP = 'INSERT' THEN

        SELECT v.estado
        INTO v_estado
        FROM proyecto.ventas v
        WHERE v.venta_id = NEW.venta_id
        FOR UPDATE;

        IF NOT FOUND THEN
            RAISE EXCEPTION
                'No existe la venta %.', NEW.venta_id;
        END IF;

        IF v_estado <> 'BORRADOR' THEN
            RAISE EXCEPTION
                'La venta % no está en BORRADOR.',
                NEW.venta_id;
        END IF;

        RETURN NEW;

    ELSIF TG_OP = 'DELETE' THEN

        SELECT v.estado
        INTO v_estado
        FROM proyecto.ventas v
        WHERE v.venta_id = OLD.venta_id
        FOR UPDATE;

        IF NOT FOUND OR v_estado <> 'BORRADOR' THEN
            RAISE EXCEPTION
                'Solo se pueden eliminar detalles de ventas en BORRADOR.';
        END IF;

        RETURN OLD;

    ELSE

        SELECT v.estado
        INTO v_estado
        FROM proyecto.ventas v
        WHERE v.venta_id = OLD.venta_id
        FOR UPDATE;

        IF NOT FOUND OR v_estado <> 'BORRADOR' THEN
            RAISE EXCEPTION
                'La venta anterior debe estar en BORRADOR.';
        END IF;

        IF OLD.venta_id IS DISTINCT FROM NEW.venta_id THEN

            SELECT v.estado
            INTO v_estado
            FROM proyecto.ventas v
            WHERE v.venta_id = NEW.venta_id
            FOR UPDATE;

            IF NOT FOUND OR v_estado <> 'BORRADOR' THEN
                RAISE EXCEPTION
                    'La nueva venta debe existir y estar en BORRADOR.';
            END IF;

        END IF;

        RETURN NEW;

    END IF;
END;
$$;


ALTER FUNCTION proyecto.fn_validar_detalle_venta_borrador() OWNER TO postgres;

--
-- Name: sp_confirmar_venta(bigint); Type: PROCEDURE; Schema: proyecto; Owner: postgres
--

CREATE PROCEDURE proyecto.sp_confirmar_venta(IN p_venta_id bigint)
    LANGUAGE plpgsql
    AS $$
BEGIN
    UPDATE proyecto.ventas
    SET estado = 'CONFIRMADA'
    WHERE venta_id = p_venta_id
      AND estado = 'BORRADOR';

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'La venta % no existe o no está en BORRADOR.',
            p_venta_id;
    END IF;
END;
$$;


ALTER PROCEDURE proyecto.sp_confirmar_venta(IN p_venta_id bigint) OWNER TO postgres;

--
-- Name: sp_recibir_compra(bigint); Type: PROCEDURE; Schema: proyecto; Owner: postgres
--

CREATE PROCEDURE proyecto.sp_recibir_compra(IN p_compra_id bigint)
    LANGUAGE plpgsql
    AS $$
BEGIN
    UPDATE proyecto.compras
    SET estado = 'RECIBIDA'
    WHERE compra_id = p_compra_id
      AND estado = 'BORRADOR';

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'La compra % no existe o no está en BORRADOR.',
            p_compra_id;
    END IF;
END;
$$;


ALTER PROCEDURE proyecto.sp_recibir_compra(IN p_compra_id bigint) OWNER TO postgres;

--
-- Name: sp_registrar_compra(bigint, bigint, jsonb, bigint); Type: PROCEDURE; Schema: proyecto; Owner: postgres
--

CREATE PROCEDURE proyecto.sp_registrar_compra(IN p_proveedor_id bigint, IN p_empleado_id bigint, IN p_detalles jsonb, INOUT p_compra_id bigint DEFAULT NULL::bigint)
    LANGUAGE plpgsql
    AS $$
DECLARE
    r JSONB;
    v_articulo_id BIGINT;
    v_cantidad INTEGER;
    v_costo NUMERIC(12,2);
BEGIN
    IF p_detalles IS NULL
       OR jsonb_typeof(p_detalles) <> 'array'
       OR jsonb_array_length(p_detalles) = 0 THEN

        RAISE EXCEPTION
            'Debe proporcionar un arreglo JSON con al menos un detalle.';

    END IF;

    INSERT INTO proyecto.compras
        (proveedor_id, empleado_id, estado, total)
    VALUES
        (p_proveedor_id, p_empleado_id, 'BORRADOR', 0)
    RETURNING compra_id INTO p_compra_id;

    FOR r IN
        SELECT value
        FROM jsonb_array_elements(p_detalles)
    LOOP

        IF NOT (
            r ? 'articulo_id'
            AND r ? 'cantidad'
            AND r ? 'costo_unitario'
        ) THEN
            RAISE EXCEPTION
                'Cada detalle de compra debe incluir articulo_id, cantidad y costo_unitario.';
        END IF;

        v_articulo_id := (r->>'articulo_id')::BIGINT;
        v_cantidad := (r->>'cantidad')::INTEGER;
        v_costo := (r->>'costo_unitario')::NUMERIC(12,2);

        IF v_cantidad <= 0 THEN
            RAISE EXCEPTION
                'La cantidad de compra debe ser mayor que cero.';
        END IF;

        IF v_costo < 0 THEN
            RAISE EXCEPTION
                'El costo unitario no puede ser negativo.';
        END IF;

        INSERT INTO proyecto.detalle_compra
            (compra_id, articulo_id, cantidad, costo_unitario)
        VALUES
            (p_compra_id, v_articulo_id, v_cantidad, v_costo);

    END LOOP;
END;
$$;


ALTER PROCEDURE proyecto.sp_registrar_compra(IN p_proveedor_id bigint, IN p_empleado_id bigint, IN p_detalles jsonb, INOUT p_compra_id bigint) OWNER TO postgres;

--
-- Name: sp_registrar_venta(bigint, bigint, jsonb, bigint); Type: PROCEDURE; Schema: proyecto; Owner: postgres
--

CREATE PROCEDURE proyecto.sp_registrar_venta(IN p_cliente_id bigint, IN p_empleado_id bigint, IN p_detalles jsonb, INOUT p_venta_id bigint DEFAULT NULL::bigint)
    LANGUAGE plpgsql
    AS $$
DECLARE
    r JSONB;
    v_articulo_id BIGINT;
    v_cantidad INTEGER;
    v_precio NUMERIC(12,2);
BEGIN
    IF p_detalles IS NULL
       OR jsonb_typeof(p_detalles) <> 'array'
       OR jsonb_array_length(p_detalles) = 0 THEN

        RAISE EXCEPTION
            'Debe proporcionar un arreglo JSON con al menos un detalle.';

    END IF;

    INSERT INTO proyecto.ventas
        (cliente_id, empleado_id, estado, total)
    VALUES
        (p_cliente_id, p_empleado_id, 'BORRADOR', 0)
    RETURNING venta_id INTO p_venta_id;

    FOR r IN
        SELECT value
        FROM jsonb_array_elements(p_detalles)
    LOOP

        IF NOT (
            r ? 'articulo_id'
            AND r ? 'cantidad'
            AND r ? 'precio_unitario'
        ) THEN
            RAISE EXCEPTION
                'Cada detalle de venta debe incluir articulo_id, cantidad y precio_unitario.';
        END IF;

        v_articulo_id := (r->>'articulo_id')::BIGINT;
        v_cantidad := (r->>'cantidad')::INTEGER;
        v_precio := (r->>'precio_unitario')::NUMERIC(12,2);

        IF v_cantidad <= 0 THEN
            RAISE EXCEPTION
                'La cantidad de venta debe ser mayor que cero.';
        END IF;

        IF v_precio < 0 THEN
            RAISE EXCEPTION
                'El precio unitario no puede ser negativo.';
        END IF;

        INSERT INTO proyecto.detalle_venta
            (venta_id, articulo_id, cantidad, precio_unitario)
        VALUES
            (p_venta_id, v_articulo_id, v_cantidad, v_precio);

    END LOOP;
END;
$$;


ALTER PROCEDURE proyecto.sp_registrar_venta(IN p_cliente_id bigint, IN p_empleado_id bigint, IN p_detalles jsonb, INOUT p_venta_id bigint) OWNER TO postgres;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: articulos; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.articulos (
    articulo_id bigint NOT NULL,
    sku character varying(30) NOT NULL,
    nombre character varying(100) NOT NULL,
    descripcion character varying(300),
    categoria character varying(60) NOT NULL,
    unidad_medida character varying(10) NOT NULL,
    precio_venta numeric(12,2) NOT NULL,
    costo_referencia numeric(12,2) DEFAULT 0 NOT NULL,
    existencia integer DEFAULT 0 NOT NULL,
    stock_minimo integer DEFAULT 0 NOT NULL,
    activo boolean DEFAULT true NOT NULL,
    CONSTRAINT articulos_costo_referencia_check CHECK ((costo_referencia >= (0)::numeric)),
    CONSTRAINT articulos_existencia_check CHECK ((existencia >= 0)),
    CONSTRAINT articulos_precio_venta_check CHECK ((precio_venta >= (0)::numeric)),
    CONSTRAINT articulos_stock_minimo_check CHECK ((stock_minimo >= 0)),
    CONSTRAINT articulos_unidad_medida_check CHECK (((unidad_medida)::text = ANY ((ARRAY['PZ'::character varying, 'L'::character varying, 'KG'::character varying, 'JGO'::character varying])::text[])))
);


ALTER TABLE proyecto.articulos OWNER TO postgres;

--
-- Name: articulos_articulo_id_seq; Type: SEQUENCE; Schema: proyecto; Owner: postgres
--

ALTER TABLE proyecto.articulos ALTER COLUMN articulo_id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME proyecto.articulos_articulo_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: auth_group; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.auth_group (
    id integer NOT NULL,
    name character varying(150) NOT NULL
);


ALTER TABLE proyecto.auth_group OWNER TO postgres;

--
-- Name: auth_group_id_seq; Type: SEQUENCE; Schema: proyecto; Owner: postgres
--

ALTER TABLE proyecto.auth_group ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME proyecto.auth_group_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: auth_group_permissions; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.auth_group_permissions (
    id bigint NOT NULL,
    group_id integer NOT NULL,
    permission_id integer NOT NULL
);


ALTER TABLE proyecto.auth_group_permissions OWNER TO postgres;

--
-- Name: auth_group_permissions_id_seq; Type: SEQUENCE; Schema: proyecto; Owner: postgres
--

ALTER TABLE proyecto.auth_group_permissions ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME proyecto.auth_group_permissions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: auth_permission; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.auth_permission (
    id integer NOT NULL,
    name character varying(255) NOT NULL,
    content_type_id integer NOT NULL,
    codename character varying(100) NOT NULL
);


ALTER TABLE proyecto.auth_permission OWNER TO postgres;

--
-- Name: auth_permission_id_seq; Type: SEQUENCE; Schema: proyecto; Owner: postgres
--

ALTER TABLE proyecto.auth_permission ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME proyecto.auth_permission_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: auth_user; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.auth_user (
    id integer NOT NULL,
    password character varying(128) NOT NULL,
    last_login timestamp with time zone,
    is_superuser boolean NOT NULL,
    username character varying(150) NOT NULL,
    first_name character varying(150) NOT NULL,
    last_name character varying(150) NOT NULL,
    email character varying(254) NOT NULL,
    is_staff boolean NOT NULL,
    is_active boolean NOT NULL,
    date_joined timestamp with time zone NOT NULL
);


ALTER TABLE proyecto.auth_user OWNER TO postgres;

--
-- Name: auth_user_groups; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.auth_user_groups (
    id bigint NOT NULL,
    user_id integer NOT NULL,
    group_id integer NOT NULL
);


ALTER TABLE proyecto.auth_user_groups OWNER TO postgres;

--
-- Name: auth_user_groups_id_seq; Type: SEQUENCE; Schema: proyecto; Owner: postgres
--

ALTER TABLE proyecto.auth_user_groups ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME proyecto.auth_user_groups_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: auth_user_id_seq; Type: SEQUENCE; Schema: proyecto; Owner: postgres
--

ALTER TABLE proyecto.auth_user ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME proyecto.auth_user_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: auth_user_user_permissions; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.auth_user_user_permissions (
    id bigint NOT NULL,
    user_id integer NOT NULL,
    permission_id integer NOT NULL
);


ALTER TABLE proyecto.auth_user_user_permissions OWNER TO postgres;

--
-- Name: auth_user_user_permissions_id_seq; Type: SEQUENCE; Schema: proyecto; Owner: postgres
--

ALTER TABLE proyecto.auth_user_user_permissions ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME proyecto.auth_user_user_permissions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: clientes; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.clientes (
    cliente_id bigint NOT NULL,
    nombre character varying(60) NOT NULL,
    apellido_paterno character varying(60) NOT NULL,
    apellido_materno character varying(60),
    telefono character varying(15) NOT NULL,
    rfc character varying(13),
    correo character varying(120),
    direccion character varying(200),
    fecha_registro timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    CONSTRAINT ck_cliente_correo_valido CHECK (((correo IS NULL) OR ((correo)::text ~* '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$'::text))),
    CONSTRAINT ck_cliente_telefono CHECK ((length(TRIM(BOTH FROM telefono)) >= 7))
);


ALTER TABLE proyecto.clientes OWNER TO postgres;

--
-- Name: clientes_cliente_id_seq; Type: SEQUENCE; Schema: proyecto; Owner: postgres
--

ALTER TABLE proyecto.clientes ALTER COLUMN cliente_id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME proyecto.clientes_cliente_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: compras; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.compras (
    compra_id bigint NOT NULL,
    proveedor_id bigint NOT NULL,
    empleado_id bigint NOT NULL,
    fecha_compra timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    estado character varying(20) DEFAULT 'BORRADOR'::character varying NOT NULL,
    total numeric(12,2) DEFAULT 0 NOT NULL,
    observaciones character varying(300),
    CONSTRAINT compras_estado_check CHECK (((estado)::text = ANY ((ARRAY['BORRADOR'::character varying, 'RECIBIDA'::character varying, 'CANCELADA'::character varying])::text[]))),
    CONSTRAINT compras_total_check CHECK ((total >= (0)::numeric))
);


ALTER TABLE proyecto.compras OWNER TO postgres;

--
-- Name: compras_compra_id_seq; Type: SEQUENCE; Schema: proyecto; Owner: postgres
--

ALTER TABLE proyecto.compras ALTER COLUMN compra_id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME proyecto.compras_compra_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: detalle_compra; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.detalle_compra (
    detalle_compra_id bigint NOT NULL,
    compra_id bigint NOT NULL,
    articulo_id bigint NOT NULL,
    cantidad integer NOT NULL,
    costo_unitario numeric(12,2) NOT NULL,
    CONSTRAINT detalle_compra_cantidad_check CHECK ((cantidad > 0)),
    CONSTRAINT detalle_compra_costo_unitario_check CHECK ((costo_unitario >= (0)::numeric))
);


ALTER TABLE proyecto.detalle_compra OWNER TO postgres;

--
-- Name: detalle_compra_detalle_compra_id_seq; Type: SEQUENCE; Schema: proyecto; Owner: postgres
--

ALTER TABLE proyecto.detalle_compra ALTER COLUMN detalle_compra_id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME proyecto.detalle_compra_detalle_compra_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: detalle_venta; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.detalle_venta (
    detalle_venta_id bigint NOT NULL,
    venta_id bigint NOT NULL,
    articulo_id bigint NOT NULL,
    cantidad integer NOT NULL,
    precio_unitario numeric(12,2) NOT NULL,
    CONSTRAINT detalle_venta_cantidad_check CHECK ((cantidad > 0)),
    CONSTRAINT detalle_venta_precio_unitario_check CHECK ((precio_unitario >= (0)::numeric))
);


ALTER TABLE proyecto.detalle_venta OWNER TO postgres;

--
-- Name: detalle_venta_detalle_venta_id_seq; Type: SEQUENCE; Schema: proyecto; Owner: postgres
--

ALTER TABLE proyecto.detalle_venta ALTER COLUMN detalle_venta_id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME proyecto.detalle_venta_detalle_venta_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: diagnosticos; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.diagnosticos (
    diagnostico_id bigint NOT NULL,
    servicio_id bigint NOT NULL,
    falla_detectada character varying(300) NOT NULL,
    recomendaciones character varying(300) NOT NULL,
    fecha_diagnostico timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    empleado_id bigint
);


ALTER TABLE proyecto.diagnosticos OWNER TO postgres;

--
-- Name: diagnosticos_diagnostico_id_seq; Type: SEQUENCE; Schema: proyecto; Owner: postgres
--

ALTER TABLE proyecto.diagnosticos ALTER COLUMN diagnostico_id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME proyecto.diagnosticos_diagnostico_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: django_admin_log; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.django_admin_log (
    id integer NOT NULL,
    action_time timestamp with time zone NOT NULL,
    object_id text,
    object_repr character varying(200) NOT NULL,
    action_flag smallint NOT NULL,
    change_message text NOT NULL,
    content_type_id integer,
    user_id integer NOT NULL,
    CONSTRAINT django_admin_log_action_flag_check CHECK ((action_flag >= 0))
);


ALTER TABLE proyecto.django_admin_log OWNER TO postgres;

--
-- Name: django_admin_log_id_seq; Type: SEQUENCE; Schema: proyecto; Owner: postgres
--

ALTER TABLE proyecto.django_admin_log ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME proyecto.django_admin_log_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: django_content_type; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.django_content_type (
    id integer NOT NULL,
    app_label character varying(100) NOT NULL,
    model character varying(100) NOT NULL
);


ALTER TABLE proyecto.django_content_type OWNER TO postgres;

--
-- Name: django_content_type_id_seq; Type: SEQUENCE; Schema: proyecto; Owner: postgres
--

ALTER TABLE proyecto.django_content_type ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME proyecto.django_content_type_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: django_migrations; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.django_migrations (
    id bigint NOT NULL,
    app character varying(255) NOT NULL,
    name character varying(255) NOT NULL,
    applied timestamp with time zone NOT NULL
);


ALTER TABLE proyecto.django_migrations OWNER TO postgres;

--
-- Name: django_migrations_id_seq; Type: SEQUENCE; Schema: proyecto; Owner: postgres
--

ALTER TABLE proyecto.django_migrations ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME proyecto.django_migrations_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: django_session; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.django_session (
    session_key character varying(40) NOT NULL,
    session_data text NOT NULL,
    expire_date timestamp with time zone NOT NULL
);


ALTER TABLE proyecto.django_session OWNER TO postgres;

--
-- Name: empleados; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.empleados (
    empleado_id bigint NOT NULL,
    nombre character varying(60) NOT NULL,
    apellido_paterno character varying(60) NOT NULL,
    apellido_materno character varying(60),
    puesto character varying(50) NOT NULL,
    nss character varying(11),
    telefono character varying(15),
    correo character varying(120),
    activo boolean DEFAULT true NOT NULL,
    CONSTRAINT ck_empleado_correo_valido CHECK (((correo IS NULL) OR ((correo)::text ~* '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$'::text)))
);


ALTER TABLE proyecto.empleados OWNER TO postgres;

--
-- Name: empleados_empleado_id_seq; Type: SEQUENCE; Schema: proyecto; Owner: postgres
--

ALTER TABLE proyecto.empleados ALTER COLUMN empleado_id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME proyecto.empleados_empleado_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: motocicletas; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.motocicletas (
    motocicleta_id bigint NOT NULL,
    numero_serie character varying(30) NOT NULL,
    marca character varying(40) DEFAULT 'Italika'::character varying NOT NULL,
    modelo character varying(50) NOT NULL,
    version character varying(30),
    anio smallint,
    color character varying(30),
    placas character varying(15),
    numero_motor character varying(30),
    cliente_id bigint NOT NULL,
    CONSTRAINT motocicletas_anio_check CHECK (((anio >= 1950) AND (anio <= 2100)))
);


ALTER TABLE proyecto.motocicletas OWNER TO postgres;

--
-- Name: motocicletas_motocicleta_id_seq; Type: SEQUENCE; Schema: proyecto; Owner: postgres
--

ALTER TABLE proyecto.motocicletas ALTER COLUMN motocicleta_id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME proyecto.motocicletas_motocicleta_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: movimientos_inventario; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.movimientos_inventario (
    movimiento_id bigint NOT NULL,
    articulo_id bigint NOT NULL,
    fecha_movimiento timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    tipo character varying(20) NOT NULL,
    cantidad integer NOT NULL,
    compra_id bigint,
    venta_id bigint,
    observaciones character varying(250),
    CONSTRAINT ck_movimiento_origen CHECK (((((tipo)::text = 'ENTRADA_COMPRA'::text) AND (compra_id IS NOT NULL) AND (venta_id IS NULL)) OR (((tipo)::text = 'SALIDA_VENTA'::text) AND (venta_id IS NOT NULL) AND (compra_id IS NULL)) OR (((tipo)::text = ANY ((ARRAY['AJUSTE_ENTRADA'::character varying, 'AJUSTE_SALIDA'::character varying])::text[])) AND (compra_id IS NULL) AND (venta_id IS NULL)))),
    CONSTRAINT movimientos_inventario_cantidad_check CHECK ((cantidad > 0)),
    CONSTRAINT movimientos_inventario_tipo_check CHECK (((tipo)::text = ANY ((ARRAY['ENTRADA_COMPRA'::character varying, 'SALIDA_VENTA'::character varying, 'AJUSTE_ENTRADA'::character varying, 'AJUSTE_SALIDA'::character varying])::text[])))
);


ALTER TABLE proyecto.movimientos_inventario OWNER TO postgres;

--
-- Name: movimientos_inventario_movimiento_id_seq; Type: SEQUENCE; Schema: proyecto; Owner: postgres
--

ALTER TABLE proyecto.movimientos_inventario ALTER COLUMN movimiento_id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME proyecto.movimientos_inventario_movimiento_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: pagos; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.pagos (
    pago_id bigint NOT NULL,
    venta_id bigint,
    servicio_id bigint,
    fecha_pago timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    importe numeric(12,2) NOT NULL,
    metodo_pago character varying(20) NOT NULL,
    referencia character varying(100),
    CONSTRAINT ck_pago_un_solo_origen CHECK ((((venta_id IS NOT NULL) AND (servicio_id IS NULL)) OR ((venta_id IS NULL) AND (servicio_id IS NOT NULL)))),
    CONSTRAINT pagos_importe_check CHECK ((importe > (0)::numeric)),
    CONSTRAINT pagos_metodo_pago_check CHECK (((metodo_pago)::text = ANY ((ARRAY['EFECTIVO'::character varying, 'TARJETA'::character varying, 'TRANSFERENCIA'::character varying, 'DEPOSITO'::character varying])::text[])))
);


ALTER TABLE proyecto.pagos OWNER TO postgres;

--
-- Name: pagos_pago_id_seq; Type: SEQUENCE; Schema: proyecto; Owner: postgres
--

ALTER TABLE proyecto.pagos ALTER COLUMN pago_id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME proyecto.pagos_pago_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: proveedor_articulo; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.proveedor_articulo (
    proveedor_id bigint NOT NULL,
    articulo_id bigint NOT NULL,
    costo_ultima_compra numeric(12,2),
    CONSTRAINT proveedor_articulo_costo_ultima_compra_check CHECK (((costo_ultima_compra IS NULL) OR (costo_ultima_compra >= (0)::numeric)))
);


ALTER TABLE proyecto.proveedor_articulo OWNER TO postgres;

--
-- Name: proveedores; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.proveedores (
    proveedor_id bigint NOT NULL,
    nombre character varying(100) NOT NULL,
    telefono character varying(15) NOT NULL,
    correo character varying(120),
    rfc character varying(13),
    direccion character varying(200),
    activo boolean DEFAULT true NOT NULL,
    CONSTRAINT ck_proveedor_correo_valido CHECK (((correo IS NULL) OR ((correo)::text ~* '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$'::text)))
);


ALTER TABLE proyecto.proveedores OWNER TO postgres;

--
-- Name: proveedores_proveedor_id_seq; Type: SEQUENCE; Schema: proyecto; Owner: postgres
--

ALTER TABLE proyecto.proveedores ALTER COLUMN proveedor_id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME proyecto.proveedores_proveedor_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: servicios; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.servicios (
    servicio_id bigint NOT NULL,
    motocicleta_id bigint NOT NULL,
    empleado_id bigint NOT NULL,
    fecha_ingreso timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    fecha_salida timestamp without time zone,
    tipo_servicio character varying(60) NOT NULL,
    descripcion character varying(300) NOT NULL,
    estado character varying(20) DEFAULT 'RECIBIDO'::character varying NOT NULL,
    costo_mano_obra numeric(12,2) DEFAULT 0 NOT NULL,
    CONSTRAINT ck_fechas_servicio CHECK (((fecha_salida IS NULL) OR (fecha_salida >= fecha_ingreso))),
    CONSTRAINT servicios_costo_mano_obra_check CHECK ((costo_mano_obra >= (0)::numeric)),
    CONSTRAINT servicios_estado_check CHECK (((estado)::text = ANY ((ARRAY['RECIBIDO'::character varying, 'DIAGNOSTICO'::character varying, 'EN_REPARACION'::character varying, 'TERMINADO'::character varying, 'ENTREGADO'::character varying, 'CANCELADO'::character varying])::text[])))
);


ALTER TABLE proyecto.servicios OWNER TO postgres;

--
-- Name: servicios_servicio_id_seq; Type: SEQUENCE; Schema: proyecto; Owner: postgres
--

ALTER TABLE proyecto.servicios ALTER COLUMN servicio_id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME proyecto.servicios_servicio_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: ventas; Type: TABLE; Schema: proyecto; Owner: postgres
--

CREATE TABLE proyecto.ventas (
    venta_id bigint NOT NULL,
    cliente_id bigint,
    empleado_id bigint NOT NULL,
    fecha_venta timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    estado character varying(20) DEFAULT 'BORRADOR'::character varying NOT NULL,
    total numeric(12,2) DEFAULT 0 NOT NULL,
    observaciones character varying(300),
    CONSTRAINT ventas_estado_check CHECK (((estado)::text = ANY ((ARRAY['BORRADOR'::character varying, 'CONFIRMADA'::character varying, 'CANCELADA'::character varying])::text[]))),
    CONSTRAINT ventas_total_check CHECK ((total >= (0)::numeric))
);


ALTER TABLE proyecto.ventas OWNER TO postgres;

--
-- Name: ventas_venta_id_seq; Type: SEQUENCE; Schema: proyecto; Owner: postgres
--

ALTER TABLE proyecto.ventas ALTER COLUMN venta_id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME proyecto.ventas_venta_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Data for Name: articulos; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.articulos (articulo_id, sku, nombre, descripcion, categoria, unidad_medida, precio_venta, costo_referencia, existencia, stock_minimo, activo) FROM stdin;
2	BUJ-001	Bujía estándar	Bujía de encendido compatible	Encendido	PZ	95.00	55.00	19	4	t
4	BAL-FR-01	Balatas delanteras	Juego de balatas delanteras	Frenos	JGO	240.00	150.00	19	3	t
5	CAD-428	Cadena 428	Cadena de transmisión	Transmisión	PZ	390.00	260.00	19	2	t
7	BAT-12V	Batería 12V	Batería para motocicleta	Eléctrico	PZ	780.00	590.00	19	2	t
8	LUB-CAD	Lubricante de cadena	Lubricante para transmisión	Lubricantes	L	145.00	90.00	19	3	t
10	MAN-UNI	Manija universal	Manija de reemplazo	Controles	PZ	110.00	65.00	19	3	t
1	ACE-10W40	Aceite 10W-40	Aceite para motor de motocicleta	Lubricantes	L	180.00	110.00	17	5	t
3	FIL-ACE-01	Filtro de aceite	Filtro de aceite para motocicleta	Filtros	PZ	130.00	80.00	21	4	t
9	FIL-AIR-01	Filtro de aire	Filtro de aire de motor	Filtros	PZ	160.00	100.00	20	3	t
6	FOC-H4	Foco H4	Foco delantero para motocicleta	Eléctrico	PZ	120.00	70.00	4	4	t
11	ITK-SPRK-01	KIT DE ARRASTRE SPTFIRE250	kit de arrastre motocileta sptfire 2025	MOTOR	JGO	600.00	450.00	4	3	t
\.


--
-- Data for Name: auth_group; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.auth_group (id, name) FROM stdin;
\.


--
-- Data for Name: auth_group_permissions; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.auth_group_permissions (id, group_id, permission_id) FROM stdin;
\.


--
-- Data for Name: auth_permission; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.auth_permission (id, name, content_type_id, codename) FROM stdin;
1	Can add log entry	1	add_logentry
2	Can change log entry	1	change_logentry
3	Can delete log entry	1	delete_logentry
4	Can view log entry	1	view_logentry
5	Can add permission	3	add_permission
6	Can change permission	3	change_permission
7	Can delete permission	3	delete_permission
8	Can view permission	3	view_permission
9	Can add group	2	add_group
10	Can change group	2	change_group
11	Can delete group	2	delete_group
12	Can view group	2	view_group
13	Can add user	4	add_user
14	Can change user	4	change_user
15	Can delete user	4	delete_user
16	Can view user	4	view_user
17	Can add content type	5	add_contenttype
18	Can change content type	5	change_contenttype
19	Can delete content type	5	delete_contenttype
20	Can view content type	5	view_contenttype
21	Can add session	6	add_session
22	Can change session	6	change_session
23	Can delete session	6	delete_session
24	Can view session	6	view_session
\.


--
-- Data for Name: auth_user; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.auth_user (id, password, last_login, is_superuser, username, first_name, last_name, email, is_staff, is_active, date_joined) FROM stdin;
1	pbkdf2_sha256$1500000$lUFa4q2NW9Dz1nDhTrxtMw$eC1Dsb5P0feqx1rNjb2bZC0lijWhBty6MyDd95NUkfM=	2026-11-30 05:47:44.385699+00	t	Pablo			pablotz1504@gmail.com	t	t	2026-11-30 05:46:12.628665+00
\.


--
-- Data for Name: auth_user_groups; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.auth_user_groups (id, user_id, group_id) FROM stdin;
\.


--
-- Data for Name: auth_user_user_permissions; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.auth_user_user_permissions (id, user_id, permission_id) FROM stdin;
\.


--
-- Data for Name: clientes; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.clientes (cliente_id, nombre, apellido_paterno, apellido_materno, telefono, rfc, correo, direccion, fecha_registro) FROM stdin;
1	Ana	Hernández	López	7711000001	HELA900101AA1	ana.hernandez@example.com	Pachuca, Hidalgo	2026-10-26 23:20:07.790171
2	Luis	Martínez	Pérez	7711000002	MAPL880202BB2	luis.martinez@example.com	Mineral de la Reforma, Hidalgo	2026-10-26 23:20:07.790171
3	María	García	Soto	7711000003	GASM920303CC3	maria.garcia@example.com	Actopan, Hidalgo	2026-10-26 23:20:07.790171
4	José	López	Ramírez	7711000004	LORJ850404DD4	jose.lopez@example.com	Tulancingo, Hidalgo	2026-10-26 23:20:07.790171
5	Fernanda	Torres	Cruz	7711000005	TOCF950505EE5	fernanda.torres@example.com	Pachuca, Hidalgo	2026-10-26 23:20:07.790171
6	Miguel	Sánchez	Flores	7711000006	SAFM900606FF6	miguel.sanchez@example.com	Tizayuca, Hidalgo	2026-10-26 23:20:07.790171
7	Daniela	Ramírez	Vega	7711000007	RAVD930707GG7	daniela.ramirez@example.com	Zempoala, Hidalgo	2026-10-26 23:20:07.790171
8	Carlos	Cruz	Mendoza	7711000008	CUMC870808HH8	carlos.cruz@example.com	Pachuca, Hidalgo	2026-10-26 23:20:07.790171
9	Sofía	Flores	Nava	7711000009	FONS960909JJ9	sofia.flores@example.com	Zapotlán, Hidalgo	2026-10-26 23:20:07.790171
10	Jorge	Vega	Ortiz	7711000010	VEOJ890101KK1	jorge.vega@example.com	Epazoyucan, Hidalgo	2026-10-26 23:20:07.790171
11	PABLO	VELAZQUEZ	TELLEZ	7712664033	QWERTYUIOP	yyo@clock.com	zafiro 10	2026-12-06 17:31:45.422893
\.


--
-- Data for Name: compras; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.compras (compra_id, proveedor_id, empleado_id, fecha_compra, estado, total, observaciones) FROM stdin;
1	1	5	2026-10-26 23:20:53.358004	RECIBIDA	2200.00	\N
2	2	5	2026-10-26 23:20:57.057079	RECIBIDA	1100.00	\N
3	3	5	2026-10-26 23:20:59.551383	RECIBIDA	1600.00	\N
4	4	10	2026-10-26 23:21:02.440142	RECIBIDA	3000.00	\N
5	5	10	2026-10-26 23:21:04.993437	RECIBIDA	5200.00	\N
6	6	5	2026-10-26 23:21:08.000109	RECIBIDA	1400.00	\N
7	7	10	2026-10-26 23:21:13.364269	RECIBIDA	11800.00	\N
8	8	5	2026-10-26 23:21:16.436391	RECIBIDA	1800.00	\N
9	9	10	2026-10-26 23:21:21.206568	RECIBIDA	2000.00	\N
10	10	5	2026-10-26 23:21:23.829392	RECIBIDA	1300.00	\N
11	3	8	2026-12-06 17:01:19.506714	RECIBIDA	80.00	\N
12	12	6	2026-12-06 17:14:51.58157	RECIBIDA	180.00	prueba de funcionamiento
13	12	6	2026-12-06 17:30:34.600673	RECIBIDA	2010.00	\N
\.


--
-- Data for Name: detalle_compra; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.detalle_compra (detalle_compra_id, compra_id, articulo_id, cantidad, costo_unitario) FROM stdin;
1	1	1	20	110.00
2	2	2	20	55.00
3	3	3	20	80.00
4	4	4	20	150.00
5	5	5	20	260.00
6	6	6	20	70.00
7	7	7	20	590.00
8	8	8	20	90.00
9	9	9	20	100.00
10	10	10	20	65.00
11	11	3	1	80.00
12	12	3	1	80.00
13	12	9	1	100.00
14	13	11	4	450.00
15	13	6	3	70.00
\.


--
-- Data for Name: detalle_venta; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.detalle_venta (detalle_venta_id, venta_id, articulo_id, cantidad, precio_unitario) FROM stdin;
1	1	1	1	180.00
2	2	2	1	95.00
3	3	3	1	130.00
4	4	4	1	240.00
5	5	5	1	390.00
6	6	6	1	120.00
7	7	7	1	780.00
8	8	8	1	145.00
9	9	9	1	160.00
10	10	10	1	110.00
11	11	1	2	180.00
12	12	6	18	120.00
\.


--
-- Data for Name: diagnosticos; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.diagnosticos (diagnostico_id, servicio_id, falla_detectada, recomendaciones, fecha_diagnostico, empleado_id) FROM stdin;
1	1	Aceite degradado	Cambiar aceite y revisar nivel periódicamente	2026-01-05 09:30:00	2
2	2	Balatas con desgaste	Sustituir balatas y revisar disco	2026-01-07 11:00:00	3
3	3	Batería con carga baja	Verificar sistema de carga y terminales	2026-01-09 12:00:00	6
4	4	Marcha irregular del motor	Revisar bujía, filtro y carburación	2026-01-11 09:00:00	9
5	5	Filtro con suciedad	Sustituir filtro y efectuar prueba de funcionamiento	2026-01-13 10:00:00	2
6	6	Cadena con tensión incorrecta	Ajustar tensión y lubricar cadena	2026-01-15 12:30:00	3
7	7	Freno trasero desajustado	Ajustar mecanismo y verificar frenado	2026-01-17 10:30:00	6
8	8	Posible obstrucción de alimentación	Inspeccionar filtro y sistema de combustible	2026-01-19 10:00:00	9
9	9	Nivel de aceite bajo	Completar nivel y revisar posibles fugas	2026-01-21 08:30:00	2
10	10	Luz delantera intermitente	Revisar conexiones, foco y regulador	2026-01-23 13:30:00	3
\.


--
-- Data for Name: django_admin_log; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.django_admin_log (id, action_time, object_id, object_repr, action_flag, change_message, content_type_id, user_id) FROM stdin;
\.


--
-- Data for Name: django_content_type; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.django_content_type (id, app_label, model) FROM stdin;
1	admin	logentry
2	auth	group
3	auth	permission
4	auth	user
5	contenttypes	contenttype
6	sessions	session
\.


--
-- Data for Name: django_migrations; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.django_migrations (id, app, name, applied) FROM stdin;
1	contenttypes	0001_initial	2026-11-30 05:27:15.239509+00
2	auth	0001_initial	2026-11-30 05:27:15.366696+00
3	admin	0001_initial	2026-11-30 05:27:15.396386+00
4	admin	0002_logentry_remove_auto_add	2026-11-30 05:27:15.407354+00
5	admin	0003_logentry_add_action_flag_choices	2026-11-30 05:27:15.415333+00
6	contenttypes	0002_remove_content_type_name	2026-11-30 05:27:15.443242+00
7	auth	0002_alter_permission_name_max_length	2026-11-30 05:27:15.452321+00
8	auth	0003_alter_user_email_max_length	2026-11-30 05:27:15.461078+00
9	auth	0004_alter_user_username_opts	2026-11-30 05:27:15.471061+00
10	auth	0005_alter_user_last_login_null	2026-11-30 05:27:15.480439+00
11	auth	0006_require_contenttypes_0002	2026-11-30 05:27:15.48159+00
12	auth	0007_alter_validators_add_error_messages	2026-11-30 05:27:15.490822+00
13	auth	0008_alter_user_username_max_length	2026-11-30 05:27:15.507266+00
14	auth	0009_alter_user_last_name_max_length	2026-11-30 05:27:15.514246+00
15	auth	0010_alter_group_name_max_length	2026-11-30 05:27:15.528208+00
16	auth	0011_update_proxy_permissions	2026-11-30 05:27:15.536187+00
17	auth	0012_alter_user_first_name_max_length	2026-11-30 05:27:15.547157+00
18	sessions	0001_initial	2026-11-30 05:27:15.563564+00
\.


--
-- Data for Name: django_session; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.django_session (session_key, session_data, expire_date) FROM stdin;
2ck5g6agewu4efkq9ud8irpxyjpk6t3q	.eJxVjMEOwiAQRP-FsyECSwGP3v0GsixbqRpISnsy_rtt0oPeJvPezFtEXJcS185znLK4CCVOv11CenLdQX5gvTdJrS7zlOSuyIN2eWuZX9fD_Tso2Mu2dsAu2xEo8Ba8Ts4SMWntB3RjUgSOM4Sz0U6ZnAwh2kBgB1TWevDi8wX-LjgT:1xXuEq:cwgR5VImImaKB84vP4GRP9A-B-XTMmVh38tA6CLDHO0	2026-12-14 05:47:44.392695+00
\.


--
-- Data for Name: empleados; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.empleados (empleado_id, nombre, apellido_paterno, apellido_materno, puesto, nss, telefono, correo, activo) FROM stdin;
1	Roberto	Méndez	Lara	Gerente	12345678901	7712000001	roberto.mendez@example.com	t
2	Paola	Ríos	Cano	Mecánica	12345678902	7712000002	paola.rios@example.com	t
3	Iván	Ortiz	Mejía	Mecánico	12345678903	7712000003	ivan.ortiz@example.com	t
4	Karla	Nava	Reyes	Vendedora	12345678904	7712000004	karla.nava@example.com	t
5	Óscar	Luna	Vargas	Almacén	12345678905	7712000005	oscar.luna@example.com	t
6	Elena	Castro	Silva	Mecánica	12345678906	7712000006	elena.castro@example.com	t
7	Hugo	Paredes	Gil	Vendedor	12345678907	7712000007	hugo.paredes@example.com	t
8	Diana	Salas	León	Administración	12345678908	7712000008	diana.salas@example.com	t
9	Marco	Aguilar	Rojas	Mecánico	12345678909	7712000009	marco.aguilar@example.com	t
10	Laura	Cervantes	Mora	Almacén	12345678910	7712000010	laura.cervantes@example.com	t
\.


--
-- Data for Name: motocicletas; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.motocicletas (motocicleta_id, numero_serie, marca, modelo, version, anio, color, placas, numero_motor, cliente_id) FROM stdin;
1	ITALIKA-SERIE-0001	Italika	FT150	Estándar	2022	Negro	HDA01A	MOTOR0001	1
2	ITALIKA-SERIE-0002	Italika	DM200	Adventure	2023	Rojo	HDA02A	MOTOR0002	2
3	ITALIKA-SERIE-0003	Italika	WS150	Sport	2021	Blanco	HDA03A	MOTOR0003	3
4	ITALIKA-SERIE-0004	Italika	FT125	Estándar	2020	Azul	HDA04A	MOTOR0004	4
5	ITALIKA-SERIE-0005	Italika	VORT-X200	Sport	2024	Negro	HDA05A	MOTOR0005	5
6	ITALIKA-SERIE-0006	Italika	DM250	Adventure	2022	Verde	HDA06A	MOTOR0006	6
7	ITALIKA-SERIE-0007	Italika	AT110	Urbana	2021	Rojo	HDA07A	MOTOR0007	7
8	ITALIKA-SERIE-0008	Italika	FT150G	Estándar	2023	Gris	HDA08A	MOTOR0008	8
9	ITALIKA-SERIE-0009	Italika	X150	Urbana	2022	Azul	HDA09A	MOTOR0009	9
10	ITALIKA-SERIE-0010	Italika	DM200	Adventure	2024	Negro	HDA10A	MOTOR0010	10
11	111111	Italika	sptfire 250	estandar	2025	gris	43NFN5	3456789	1
\.


--
-- Data for Name: movimientos_inventario; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.movimientos_inventario (movimiento_id, articulo_id, fecha_movimiento, tipo, cantidad, compra_id, venta_id, observaciones) FROM stdin;
1	1	2026-10-26 23:21:51.834907	ENTRADA_COMPRA	20	1	\N	Entrada automática por recepción de compra
2	2	2026-10-26 23:22:43.301732	ENTRADA_COMPRA	20	2	\N	Entrada automática por recepción de compra
3	3	2026-10-26 23:22:46.928798	ENTRADA_COMPRA	20	3	\N	Entrada automática por recepción de compra
4	4	2026-10-26 23:22:49.073149	ENTRADA_COMPRA	20	4	\N	Entrada automática por recepción de compra
5	5	2026-10-26 23:22:51.21093	ENTRADA_COMPRA	20	5	\N	Entrada automática por recepción de compra
6	6	2026-10-26 23:22:53.345695	ENTRADA_COMPRA	20	6	\N	Entrada automática por recepción de compra
7	7	2026-10-26 23:22:55.208428	ENTRADA_COMPRA	20	7	\N	Entrada automática por recepción de compra
8	8	2026-10-26 23:22:57.849369	ENTRADA_COMPRA	20	8	\N	Entrada automática por recepción de compra
9	9	2026-10-26 23:22:59.941895	ENTRADA_COMPRA	20	9	\N	Entrada automática por recepción de compra
10	10	2026-10-26 23:23:02.668981	ENTRADA_COMPRA	20	10	\N	Entrada automática por recepción de compra
11	1	2026-10-26 23:28:13.342716	SALIDA_VENTA	1	\N	1	Salida automática por confirmación de venta
12	2	2026-10-26 23:28:15.441152	SALIDA_VENTA	1	\N	2	Salida automática por confirmación de venta
13	3	2026-10-26 23:28:17.614661	SALIDA_VENTA	1	\N	3	Salida automática por confirmación de venta
14	4	2026-10-26 23:28:20.684074	SALIDA_VENTA	1	\N	4	Salida automática por confirmación de venta
15	5	2026-10-26 23:28:23.025934	SALIDA_VENTA	1	\N	5	Salida automática por confirmación de venta
16	6	2026-10-26 23:28:25.117926	SALIDA_VENTA	1	\N	6	Salida automática por confirmación de venta
17	7	2026-10-26 23:28:27.548804	SALIDA_VENTA	1	\N	7	Salida automática por confirmación de venta
18	8	2026-10-26 23:28:29.680696	SALIDA_VENTA	1	\N	8	Salida automática por confirmación de venta
19	9	2026-10-26 23:28:32.121967	SALIDA_VENTA	1	\N	9	Salida automática por confirmación de venta
20	10	2026-10-26 23:28:34.581731	SALIDA_VENTA	1	\N	10	Salida automática por confirmación de venta
21	1	2026-11-30 06:45:55.633677	SALIDA_VENTA	2	\N	11	Salida automática por confirmación de venta
22	6	2026-11-30 15:24:30.271676	SALIDA_VENTA	18	\N	12	Salida automática por confirmación de venta
23	3	2026-12-06 17:01:23.669843	ENTRADA_COMPRA	1	11	\N	Entrada automática por recepción de compra
24	3	2026-12-06 17:14:53.774238	ENTRADA_COMPRA	1	12	\N	Entrada automática por recepción de compra
25	9	2026-12-06 17:14:53.774238	ENTRADA_COMPRA	1	12	\N	Entrada automática por recepción de compra
26	6	2026-12-06 17:30:34.600673	ENTRADA_COMPRA	3	13	\N	Entrada automática por recepción de compra
27	11	2026-12-06 17:30:34.600673	ENTRADA_COMPRA	4	13	\N	Entrada automática por recepción de compra
\.


--
-- Data for Name: pagos; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.pagos (pago_id, venta_id, servicio_id, fecha_pago, importe, metodo_pago, referencia) FROM stdin;
1	\N	1	2026-01-05 12:00:00	350.00	EFECTIVO	PAGO-SRV-001
2	\N	2	2026-01-07 12:00:00	250.00	TARJETA	PAGO-SRV-002-A
3	\N	3	2026-01-09 15:00:00	450.00	TRANSFERENCIA	PAGO-SRV-003
4	\N	4	2026-01-11 12:00:00	300.00	EFECTIVO	PAGO-SRV-004-A
5	\N	5	2026-01-13 13:00:00	400.00	TARJETA	PAGO-SRV-005
6	\N	6	2026-01-15 13:00:00	200.00	EFECTIVO	PAGO-SRV-006-A
7	\N	7	2026-01-17 12:30:00	300.00	TRANSFERENCIA	PAGO-SRV-007
8	\N	8	2026-01-19 11:00:00	325.00	TARJETA	PAGO-SRV-008-A
9	\N	9	2026-01-21 11:00:00	320.00	EFECTIVO	PAGO-SRV-009
10	\N	10	2026-01-23 14:00:00	210.00	TRANSFERENCIA	PAGO-SRV-010-A
11	11	\N	2026-11-30 06:50:25.980266	300.00	TARJETA	0987654
12	10	\N	2026-11-30 06:50:42.588791	65.00	EFECTIVO	5
13	11	\N	2026-11-30 06:55:05.423329	70.00	EFECTIVO	\N
14	12	\N	2026-11-30 15:24:41.902992	2160.00	EFECTIVO	765432
\.


--
-- Data for Name: proveedor_articulo; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.proveedor_articulo (proveedor_id, articulo_id, costo_ultima_compra) FROM stdin;
1	1	110.00
2	2	55.00
4	4	150.00
5	5	260.00
6	6	70.00
7	7	590.00
8	8	90.00
9	9	100.00
10	10	65.00
11	3	\N
3	3	80.00
12	3	80.00
12	9	100.00
12	6	70.00
12	11	450.00
\.


--
-- Data for Name: proveedores; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.proveedores (proveedor_id, nombre, telefono, correo, rfc, direccion, activo) FROM stdin;
1	Refacciones del Centro	7713000001	ventas1@example.com	RCE010101AA1	Pachuca, Hidalgo	t
2	Distribuidora Moto Partes	7713000002	ventas2@example.com	DMP020202BB2	Ciudad de México	t
3	Suministros Hidalgo	7713000003	ventas3@example.com	SUH030303CC3	Tulancingo, Hidalgo	t
4	Moto Repuestos Nacionales	7713000004	ventas4@example.com	MRN040404DD4	Querétaro, Querétaro	t
5	Lubricantes del Valle	7713000005	ventas5@example.com	LVA050505EE5	Tula, Hidalgo	t
6	Eléctrica de Motocicletas	7713000006	ventas6@example.com	EDM060606FF6	Puebla, Puebla	t
7	Partes y Accesorios MX	7713000007	ventas7@example.com	PAM070707GG7	Toluca, Estado de México	t
8	Comercializadora de Filtros	7713000008	ventas8@example.com	CDF080808HH8	León, Guanajuato	t
9	Refaccionaria La Ruta	7713000009	ventas9@example.com	RLR090909JJ9	Pachuca, Hidalgo	t
10	Moto Insumos del Bajío	7713000010	ventas10@example.com	MIB101010KK1	Celaya, Guanajuato	t
11	prueba	1234567890	ggg@gmail.com	OIUYTREW	\N	t
12	prueba2	0192837465	lalalal@gmail.com	YETRICO017	\N	t
\.


--
-- Data for Name: servicios; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.servicios (servicio_id, motocicleta_id, empleado_id, fecha_ingreso, fecha_salida, tipo_servicio, descripcion, estado, costo_mano_obra) FROM stdin;
1	1	2	2026-01-05 09:00:00	2026-01-05 12:00:00	Servicio preventivo	Cambio de aceite y revisión general	TERMINADO	350.00
2	2	3	2026-01-07 10:00:00	\N	Sistema de frenos	Revisión de balatas y ajuste de freno	EN_REPARACION	500.00
3	3	6	2026-01-09 11:00:00	2026-01-09 15:00:00	Sistema eléctrico	Revisión de batería y cableado	TERMINADO	450.00
4	4	9	2026-01-11 08:30:00	\N	Afinación	Ajuste de motor y carburación	DIAGNOSTICO	600.00
5	5	2	2026-01-13 09:15:00	2026-01-13 13:00:00	Servicio preventivo	Cambio de filtros y revisión	TERMINADO	400.00
6	6	3	2026-01-15 12:00:00	\N	Transmisión	Inspección de cadena y sprockets	RECIBIDO	550.00
7	7	6	2026-01-17 10:00:00	2026-01-17 12:30:00	Sistema de frenos	Revisión y ajuste de frenos	TERMINADO	300.00
8	8	9	2026-01-19 09:00:00	\N	Afinación	Diagnóstico de pérdida de potencia	DIAGNOSTICO	650.00
9	9	2	2026-01-21 08:00:00	2026-01-21 11:00:00	Servicio preventivo	Inspección de niveles y tornillería	TERMINADO	320.00
10	10	3	2026-01-23 13:00:00	\N	Sistema eléctrico	Revisión de luces y carga	RECIBIDO	420.00
\.


--
-- Data for Name: ventas; Type: TABLE DATA; Schema: proyecto; Owner: postgres
--

COPY proyecto.ventas (venta_id, cliente_id, empleado_id, fecha_venta, estado, total, observaciones) FROM stdin;
1	1	4	2026-10-26 23:27:44.362964	CONFIRMADA	180.00	\N
2	2	7	2026-10-26 23:27:47.459444	CONFIRMADA	95.00	\N
3	3	4	2026-10-26 23:27:50.299296	CONFIRMADA	130.00	\N
4	4	7	2026-10-26 23:27:53.228093	CONFIRMADA	240.00	\N
5	5	4	2026-10-26 23:27:55.834893	CONFIRMADA	390.00	\N
6	6	7	2026-10-26 23:27:58.714895	CONFIRMADA	120.00	\N
7	7	4	2026-10-26 23:28:01.508783	CONFIRMADA	780.00	\N
8	8	7	2026-10-26 23:28:04.567847	CONFIRMADA	145.00	\N
9	9	4	2026-10-26 23:28:07.354124	CONFIRMADA	160.00	\N
10	10	7	2026-10-26 23:28:09.459485	CONFIRMADA	110.00	\N
11	1	7	2026-11-30 06:45:55.633677	CONFIRMADA	360.00	necesario
12	3	5	2026-11-30 15:24:30.271676	CONFIRMADA	2160.00	complemento
\.


--
-- Name: articulos_articulo_id_seq; Type: SEQUENCE SET; Schema: proyecto; Owner: postgres
--

SELECT pg_catalog.setval('proyecto.articulos_articulo_id_seq', 11, true);


--
-- Name: auth_group_id_seq; Type: SEQUENCE SET; Schema: proyecto; Owner: postgres
--

SELECT pg_catalog.setval('proyecto.auth_group_id_seq', 1, false);


--
-- Name: auth_group_permissions_id_seq; Type: SEQUENCE SET; Schema: proyecto; Owner: postgres
--

SELECT pg_catalog.setval('proyecto.auth_group_permissions_id_seq', 1, false);


--
-- Name: auth_permission_id_seq; Type: SEQUENCE SET; Schema: proyecto; Owner: postgres
--

SELECT pg_catalog.setval('proyecto.auth_permission_id_seq', 24, true);


--
-- Name: auth_user_groups_id_seq; Type: SEQUENCE SET; Schema: proyecto; Owner: postgres
--

SELECT pg_catalog.setval('proyecto.auth_user_groups_id_seq', 1, false);


--
-- Name: auth_user_id_seq; Type: SEQUENCE SET; Schema: proyecto; Owner: postgres
--

SELECT pg_catalog.setval('proyecto.auth_user_id_seq', 1, true);


--
-- Name: auth_user_user_permissions_id_seq; Type: SEQUENCE SET; Schema: proyecto; Owner: postgres
--

SELECT pg_catalog.setval('proyecto.auth_user_user_permissions_id_seq', 1, false);


--
-- Name: clientes_cliente_id_seq; Type: SEQUENCE SET; Schema: proyecto; Owner: postgres
--

SELECT pg_catalog.setval('proyecto.clientes_cliente_id_seq', 11, true);


--
-- Name: compras_compra_id_seq; Type: SEQUENCE SET; Schema: proyecto; Owner: postgres
--

SELECT pg_catalog.setval('proyecto.compras_compra_id_seq', 13, true);


--
-- Name: detalle_compra_detalle_compra_id_seq; Type: SEQUENCE SET; Schema: proyecto; Owner: postgres
--

SELECT pg_catalog.setval('proyecto.detalle_compra_detalle_compra_id_seq', 15, true);


--
-- Name: detalle_venta_detalle_venta_id_seq; Type: SEQUENCE SET; Schema: proyecto; Owner: postgres
--

SELECT pg_catalog.setval('proyecto.detalle_venta_detalle_venta_id_seq', 12, true);


--
-- Name: diagnosticos_diagnostico_id_seq; Type: SEQUENCE SET; Schema: proyecto; Owner: postgres
--

SELECT pg_catalog.setval('proyecto.diagnosticos_diagnostico_id_seq', 10, true);


--
-- Name: django_admin_log_id_seq; Type: SEQUENCE SET; Schema: proyecto; Owner: postgres
--

SELECT pg_catalog.setval('proyecto.django_admin_log_id_seq', 1, false);


--
-- Name: django_content_type_id_seq; Type: SEQUENCE SET; Schema: proyecto; Owner: postgres
--

SELECT pg_catalog.setval('proyecto.django_content_type_id_seq', 6, true);


--
-- Name: django_migrations_id_seq; Type: SEQUENCE SET; Schema: proyecto; Owner: postgres
--

SELECT pg_catalog.setval('proyecto.django_migrations_id_seq', 18, true);


--
-- Name: empleados_empleado_id_seq; Type: SEQUENCE SET; Schema: proyecto; Owner: postgres
--

SELECT pg_catalog.setval('proyecto.empleados_empleado_id_seq', 10, true);


--
-- Name: motocicletas_motocicleta_id_seq; Type: SEQUENCE SET; Schema: proyecto; Owner: postgres
--

SELECT pg_catalog.setval('proyecto.motocicletas_motocicleta_id_seq', 11, true);


--
-- Name: movimientos_inventario_movimiento_id_seq; Type: SEQUENCE SET; Schema: proyecto; Owner: postgres
--

SELECT pg_catalog.setval('proyecto.movimientos_inventario_movimiento_id_seq', 27, true);


--
-- Name: pagos_pago_id_seq; Type: SEQUENCE SET; Schema: proyecto; Owner: postgres
--

SELECT pg_catalog.setval('proyecto.pagos_pago_id_seq', 14, true);


--
-- Name: proveedores_proveedor_id_seq; Type: SEQUENCE SET; Schema: proyecto; Owner: postgres
--

SELECT pg_catalog.setval('proyecto.proveedores_proveedor_id_seq', 12, true);


--
-- Name: servicios_servicio_id_seq; Type: SEQUENCE SET; Schema: proyecto; Owner: postgres
--

SELECT pg_catalog.setval('proyecto.servicios_servicio_id_seq', 10, true);


--
-- Name: ventas_venta_id_seq; Type: SEQUENCE SET; Schema: proyecto; Owner: postgres
--

SELECT pg_catalog.setval('proyecto.ventas_venta_id_seq', 12, true);


--
-- Name: articulos articulos_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.articulos
    ADD CONSTRAINT articulos_pkey PRIMARY KEY (articulo_id);


--
-- Name: articulos articulos_sku_key; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.articulos
    ADD CONSTRAINT articulos_sku_key UNIQUE (sku);


--
-- Name: auth_group auth_group_name_key; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.auth_group
    ADD CONSTRAINT auth_group_name_key UNIQUE (name);


--
-- Name: auth_group_permissions auth_group_permissions_group_id_permission_id_0cd325b0_uniq; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.auth_group_permissions
    ADD CONSTRAINT auth_group_permissions_group_id_permission_id_0cd325b0_uniq UNIQUE (group_id, permission_id);


--
-- Name: auth_group_permissions auth_group_permissions_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.auth_group_permissions
    ADD CONSTRAINT auth_group_permissions_pkey PRIMARY KEY (id);


--
-- Name: auth_group auth_group_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.auth_group
    ADD CONSTRAINT auth_group_pkey PRIMARY KEY (id);


--
-- Name: auth_permission auth_permission_content_type_id_codename_01ab375a_uniq; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.auth_permission
    ADD CONSTRAINT auth_permission_content_type_id_codename_01ab375a_uniq UNIQUE (content_type_id, codename);


--
-- Name: auth_permission auth_permission_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.auth_permission
    ADD CONSTRAINT auth_permission_pkey PRIMARY KEY (id);


--
-- Name: auth_user_groups auth_user_groups_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.auth_user_groups
    ADD CONSTRAINT auth_user_groups_pkey PRIMARY KEY (id);


--
-- Name: auth_user_groups auth_user_groups_user_id_group_id_94350c0c_uniq; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.auth_user_groups
    ADD CONSTRAINT auth_user_groups_user_id_group_id_94350c0c_uniq UNIQUE (user_id, group_id);


--
-- Name: auth_user auth_user_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.auth_user
    ADD CONSTRAINT auth_user_pkey PRIMARY KEY (id);


--
-- Name: auth_user_user_permissions auth_user_user_permissions_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.auth_user_user_permissions
    ADD CONSTRAINT auth_user_user_permissions_pkey PRIMARY KEY (id);


--
-- Name: auth_user_user_permissions auth_user_user_permissions_user_id_permission_id_14a6b632_uniq; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.auth_user_user_permissions
    ADD CONSTRAINT auth_user_user_permissions_user_id_permission_id_14a6b632_uniq UNIQUE (user_id, permission_id);


--
-- Name: auth_user auth_user_username_key; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.auth_user
    ADD CONSTRAINT auth_user_username_key UNIQUE (username);


--
-- Name: clientes clientes_correo_key; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.clientes
    ADD CONSTRAINT clientes_correo_key UNIQUE (correo);


--
-- Name: clientes clientes_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.clientes
    ADD CONSTRAINT clientes_pkey PRIMARY KEY (cliente_id);


--
-- Name: clientes clientes_rfc_key; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.clientes
    ADD CONSTRAINT clientes_rfc_key UNIQUE (rfc);


--
-- Name: compras compras_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.compras
    ADD CONSTRAINT compras_pkey PRIMARY KEY (compra_id);


--
-- Name: detalle_compra detalle_compra_compra_id_articulo_id_key; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.detalle_compra
    ADD CONSTRAINT detalle_compra_compra_id_articulo_id_key UNIQUE (compra_id, articulo_id);


--
-- Name: detalle_compra detalle_compra_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.detalle_compra
    ADD CONSTRAINT detalle_compra_pkey PRIMARY KEY (detalle_compra_id);


--
-- Name: detalle_venta detalle_venta_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.detalle_venta
    ADD CONSTRAINT detalle_venta_pkey PRIMARY KEY (detalle_venta_id);


--
-- Name: detalle_venta detalle_venta_venta_id_articulo_id_key; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.detalle_venta
    ADD CONSTRAINT detalle_venta_venta_id_articulo_id_key UNIQUE (venta_id, articulo_id);


--
-- Name: diagnosticos diagnosticos_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.diagnosticos
    ADD CONSTRAINT diagnosticos_pkey PRIMARY KEY (diagnostico_id);


--
-- Name: django_admin_log django_admin_log_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.django_admin_log
    ADD CONSTRAINT django_admin_log_pkey PRIMARY KEY (id);


--
-- Name: django_content_type django_content_type_app_label_model_76bd3d3b_uniq; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.django_content_type
    ADD CONSTRAINT django_content_type_app_label_model_76bd3d3b_uniq UNIQUE (app_label, model);


--
-- Name: django_content_type django_content_type_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.django_content_type
    ADD CONSTRAINT django_content_type_pkey PRIMARY KEY (id);


--
-- Name: django_migrations django_migrations_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.django_migrations
    ADD CONSTRAINT django_migrations_pkey PRIMARY KEY (id);


--
-- Name: django_session django_session_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.django_session
    ADD CONSTRAINT django_session_pkey PRIMARY KEY (session_key);


--
-- Name: empleados empleados_correo_key; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.empleados
    ADD CONSTRAINT empleados_correo_key UNIQUE (correo);


--
-- Name: empleados empleados_nss_key; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.empleados
    ADD CONSTRAINT empleados_nss_key UNIQUE (nss);


--
-- Name: empleados empleados_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.empleados
    ADD CONSTRAINT empleados_pkey PRIMARY KEY (empleado_id);


--
-- Name: motocicletas motocicletas_numero_motor_key; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.motocicletas
    ADD CONSTRAINT motocicletas_numero_motor_key UNIQUE (numero_motor);


--
-- Name: motocicletas motocicletas_numero_serie_key; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.motocicletas
    ADD CONSTRAINT motocicletas_numero_serie_key UNIQUE (numero_serie);


--
-- Name: motocicletas motocicletas_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.motocicletas
    ADD CONSTRAINT motocicletas_pkey PRIMARY KEY (motocicleta_id);


--
-- Name: motocicletas motocicletas_placas_key; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.motocicletas
    ADD CONSTRAINT motocicletas_placas_key UNIQUE (placas);


--
-- Name: movimientos_inventario movimientos_inventario_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.movimientos_inventario
    ADD CONSTRAINT movimientos_inventario_pkey PRIMARY KEY (movimiento_id);


--
-- Name: pagos pagos_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.pagos
    ADD CONSTRAINT pagos_pkey PRIMARY KEY (pago_id);


--
-- Name: proveedor_articulo proveedor_articulo_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.proveedor_articulo
    ADD CONSTRAINT proveedor_articulo_pkey PRIMARY KEY (proveedor_id, articulo_id);


--
-- Name: proveedores proveedores_correo_key; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.proveedores
    ADD CONSTRAINT proveedores_correo_key UNIQUE (correo);


--
-- Name: proveedores proveedores_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.proveedores
    ADD CONSTRAINT proveedores_pkey PRIMARY KEY (proveedor_id);


--
-- Name: proveedores proveedores_rfc_key; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.proveedores
    ADD CONSTRAINT proveedores_rfc_key UNIQUE (rfc);


--
-- Name: servicios servicios_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.servicios
    ADD CONSTRAINT servicios_pkey PRIMARY KEY (servicio_id);


--
-- Name: ventas ventas_pkey; Type: CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.ventas
    ADD CONSTRAINT ventas_pkey PRIMARY KEY (venta_id);


--
-- Name: auth_group_name_a6ea08ec_like; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX auth_group_name_a6ea08ec_like ON proyecto.auth_group USING btree (name varchar_pattern_ops);


--
-- Name: auth_group_permissions_group_id_b120cbf9; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX auth_group_permissions_group_id_b120cbf9 ON proyecto.auth_group_permissions USING btree (group_id);


--
-- Name: auth_group_permissions_permission_id_84c5c92e; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX auth_group_permissions_permission_id_84c5c92e ON proyecto.auth_group_permissions USING btree (permission_id);


--
-- Name: auth_permission_content_type_id_2f476e4b; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX auth_permission_content_type_id_2f476e4b ON proyecto.auth_permission USING btree (content_type_id);


--
-- Name: auth_user_groups_group_id_97559544; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX auth_user_groups_group_id_97559544 ON proyecto.auth_user_groups USING btree (group_id);


--
-- Name: auth_user_groups_user_id_6a12ed8b; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX auth_user_groups_user_id_6a12ed8b ON proyecto.auth_user_groups USING btree (user_id);


--
-- Name: auth_user_user_permissions_permission_id_1fbb5f2c; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX auth_user_user_permissions_permission_id_1fbb5f2c ON proyecto.auth_user_user_permissions USING btree (permission_id);


--
-- Name: auth_user_user_permissions_user_id_a95ead1b; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX auth_user_user_permissions_user_id_a95ead1b ON proyecto.auth_user_user_permissions USING btree (user_id);


--
-- Name: auth_user_username_6821ab7c_like; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX auth_user_username_6821ab7c_like ON proyecto.auth_user USING btree (username varchar_pattern_ops);


--
-- Name: django_admin_log_content_type_id_c4bce8eb; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX django_admin_log_content_type_id_c4bce8eb ON proyecto.django_admin_log USING btree (content_type_id);


--
-- Name: django_admin_log_user_id_c564eba6; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX django_admin_log_user_id_c564eba6 ON proyecto.django_admin_log USING btree (user_id);


--
-- Name: django_session_expire_date_a5c62663; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX django_session_expire_date_a5c62663 ON proyecto.django_session USING btree (expire_date);


--
-- Name: django_session_session_key_c0390e0f_like; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX django_session_session_key_c0390e0f_like ON proyecto.django_session USING btree (session_key varchar_pattern_ops);


--
-- Name: idx_compras_proveedor_fecha; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX idx_compras_proveedor_fecha ON proyecto.compras USING btree (proveedor_id, fecha_compra DESC);


--
-- Name: idx_detalle_compra_articulo; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX idx_detalle_compra_articulo ON proyecto.detalle_compra USING btree (articulo_id);


--
-- Name: idx_detalle_venta_articulo; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX idx_detalle_venta_articulo ON proyecto.detalle_venta USING btree (articulo_id);


--
-- Name: idx_diagnosticos_servicio; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX idx_diagnosticos_servicio ON proyecto.diagnosticos USING btree (servicio_id);


--
-- Name: idx_motocicletas_cliente; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX idx_motocicletas_cliente ON proyecto.motocicletas USING btree (cliente_id);


--
-- Name: idx_movimientos_articulo_fecha; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX idx_movimientos_articulo_fecha ON proyecto.movimientos_inventario USING btree (articulo_id, fecha_movimiento DESC);


--
-- Name: idx_movimientos_inventario_articulo_id; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX idx_movimientos_inventario_articulo_id ON proyecto.movimientos_inventario USING btree (articulo_id);


--
-- Name: idx_pagos_servicio; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX idx_pagos_servicio ON proyecto.pagos USING btree (servicio_id);


--
-- Name: idx_pagos_venta; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX idx_pagos_venta ON proyecto.pagos USING btree (venta_id);


--
-- Name: idx_servicios_motocicleta_fecha; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX idx_servicios_motocicleta_fecha ON proyecto.servicios USING btree (motocicleta_id, fecha_ingreso DESC);


--
-- Name: idx_ventas_cliente_fecha; Type: INDEX; Schema: proyecto; Owner: postgres
--

CREATE INDEX idx_ventas_cliente_fecha ON proyecto.ventas USING btree (cliente_id, fecha_venta DESC);


--
-- Name: compras trg_compra_inventario; Type: TRIGGER; Schema: proyecto; Owner: postgres
--

CREATE TRIGGER trg_compra_inventario AFTER UPDATE OF estado ON proyecto.compras FOR EACH ROW EXECUTE FUNCTION proyecto.fn_aplicar_compra_inventario();


--
-- Name: detalle_compra trg_total_detalle_compra; Type: TRIGGER; Schema: proyecto; Owner: postgres
--

CREATE TRIGGER trg_total_detalle_compra AFTER INSERT OR DELETE OR UPDATE ON proyecto.detalle_compra FOR EACH ROW EXECUTE FUNCTION proyecto.fn_recalcular_total_compra();


--
-- Name: detalle_venta trg_total_detalle_venta; Type: TRIGGER; Schema: proyecto; Owner: postgres
--

CREATE TRIGGER trg_total_detalle_venta AFTER INSERT OR DELETE OR UPDATE ON proyecto.detalle_venta FOR EACH ROW EXECUTE FUNCTION proyecto.fn_recalcular_total_venta();


--
-- Name: detalle_compra trg_validar_detalle_compra; Type: TRIGGER; Schema: proyecto; Owner: postgres
--

CREATE TRIGGER trg_validar_detalle_compra BEFORE INSERT OR DELETE OR UPDATE ON proyecto.detalle_compra FOR EACH ROW EXECUTE FUNCTION proyecto.fn_validar_detalle_compra_borrador();


--
-- Name: detalle_venta trg_validar_detalle_venta; Type: TRIGGER; Schema: proyecto; Owner: postgres
--

CREATE TRIGGER trg_validar_detalle_venta BEFORE INSERT OR DELETE OR UPDATE ON proyecto.detalle_venta FOR EACH ROW EXECUTE FUNCTION proyecto.fn_validar_detalle_venta_borrador();


--
-- Name: ventas trg_venta_inventario; Type: TRIGGER; Schema: proyecto; Owner: postgres
--

CREATE TRIGGER trg_venta_inventario BEFORE UPDATE OF estado ON proyecto.ventas FOR EACH ROW EXECUTE FUNCTION proyecto.fn_aplicar_venta_inventario();


--
-- Name: auth_group_permissions auth_group_permissio_permission_id_84c5c92e_fk_auth_perm; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.auth_group_permissions
    ADD CONSTRAINT auth_group_permissio_permission_id_84c5c92e_fk_auth_perm FOREIGN KEY (permission_id) REFERENCES proyecto.auth_permission(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: auth_group_permissions auth_group_permissions_group_id_b120cbf9_fk_auth_group_id; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.auth_group_permissions
    ADD CONSTRAINT auth_group_permissions_group_id_b120cbf9_fk_auth_group_id FOREIGN KEY (group_id) REFERENCES proyecto.auth_group(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: auth_permission auth_permission_content_type_id_2f476e4b_fk_django_co; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.auth_permission
    ADD CONSTRAINT auth_permission_content_type_id_2f476e4b_fk_django_co FOREIGN KEY (content_type_id) REFERENCES proyecto.django_content_type(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: auth_user_groups auth_user_groups_group_id_97559544_fk_auth_group_id; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.auth_user_groups
    ADD CONSTRAINT auth_user_groups_group_id_97559544_fk_auth_group_id FOREIGN KEY (group_id) REFERENCES proyecto.auth_group(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: auth_user_groups auth_user_groups_user_id_6a12ed8b_fk_auth_user_id; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.auth_user_groups
    ADD CONSTRAINT auth_user_groups_user_id_6a12ed8b_fk_auth_user_id FOREIGN KEY (user_id) REFERENCES proyecto.auth_user(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: auth_user_user_permissions auth_user_user_permi_permission_id_1fbb5f2c_fk_auth_perm; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.auth_user_user_permissions
    ADD CONSTRAINT auth_user_user_permi_permission_id_1fbb5f2c_fk_auth_perm FOREIGN KEY (permission_id) REFERENCES proyecto.auth_permission(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: auth_user_user_permissions auth_user_user_permissions_user_id_a95ead1b_fk_auth_user_id; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.auth_user_user_permissions
    ADD CONSTRAINT auth_user_user_permissions_user_id_a95ead1b_fk_auth_user_id FOREIGN KEY (user_id) REFERENCES proyecto.auth_user(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: compras compras_empleado_id_fkey; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.compras
    ADD CONSTRAINT compras_empleado_id_fkey FOREIGN KEY (empleado_id) REFERENCES proyecto.empleados(empleado_id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: compras compras_proveedor_id_fkey; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.compras
    ADD CONSTRAINT compras_proveedor_id_fkey FOREIGN KEY (proveedor_id) REFERENCES proyecto.proveedores(proveedor_id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: detalle_compra detalle_compra_articulo_id_fkey; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.detalle_compra
    ADD CONSTRAINT detalle_compra_articulo_id_fkey FOREIGN KEY (articulo_id) REFERENCES proyecto.articulos(articulo_id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: detalle_compra detalle_compra_compra_id_fkey; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.detalle_compra
    ADD CONSTRAINT detalle_compra_compra_id_fkey FOREIGN KEY (compra_id) REFERENCES proyecto.compras(compra_id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: detalle_venta detalle_venta_articulo_id_fkey; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.detalle_venta
    ADD CONSTRAINT detalle_venta_articulo_id_fkey FOREIGN KEY (articulo_id) REFERENCES proyecto.articulos(articulo_id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: detalle_venta detalle_venta_venta_id_fkey; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.detalle_venta
    ADD CONSTRAINT detalle_venta_venta_id_fkey FOREIGN KEY (venta_id) REFERENCES proyecto.ventas(venta_id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: diagnosticos diagnosticos_empleado_id_fkey; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.diagnosticos
    ADD CONSTRAINT diagnosticos_empleado_id_fkey FOREIGN KEY (empleado_id) REFERENCES proyecto.empleados(empleado_id) ON UPDATE CASCADE ON DELETE SET NULL;


--
-- Name: diagnosticos diagnosticos_servicio_id_fkey; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.diagnosticos
    ADD CONSTRAINT diagnosticos_servicio_id_fkey FOREIGN KEY (servicio_id) REFERENCES proyecto.servicios(servicio_id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: django_admin_log django_admin_log_content_type_id_c4bce8eb_fk_django_co; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.django_admin_log
    ADD CONSTRAINT django_admin_log_content_type_id_c4bce8eb_fk_django_co FOREIGN KEY (content_type_id) REFERENCES proyecto.django_content_type(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: django_admin_log django_admin_log_user_id_c564eba6_fk_auth_user_id; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.django_admin_log
    ADD CONSTRAINT django_admin_log_user_id_c564eba6_fk_auth_user_id FOREIGN KEY (user_id) REFERENCES proyecto.auth_user(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: motocicletas motocicletas_cliente_id_fkey; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.motocicletas
    ADD CONSTRAINT motocicletas_cliente_id_fkey FOREIGN KEY (cliente_id) REFERENCES proyecto.clientes(cliente_id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: movimientos_inventario movimientos_inventario_articulo_id_fkey; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.movimientos_inventario
    ADD CONSTRAINT movimientos_inventario_articulo_id_fkey FOREIGN KEY (articulo_id) REFERENCES proyecto.articulos(articulo_id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: movimientos_inventario movimientos_inventario_compra_id_fkey; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.movimientos_inventario
    ADD CONSTRAINT movimientos_inventario_compra_id_fkey FOREIGN KEY (compra_id) REFERENCES proyecto.compras(compra_id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: movimientos_inventario movimientos_inventario_venta_id_fkey; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.movimientos_inventario
    ADD CONSTRAINT movimientos_inventario_venta_id_fkey FOREIGN KEY (venta_id) REFERENCES proyecto.ventas(venta_id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: pagos pagos_servicio_id_fkey; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.pagos
    ADD CONSTRAINT pagos_servicio_id_fkey FOREIGN KEY (servicio_id) REFERENCES proyecto.servicios(servicio_id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: pagos pagos_venta_id_fkey; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.pagos
    ADD CONSTRAINT pagos_venta_id_fkey FOREIGN KEY (venta_id) REFERENCES proyecto.ventas(venta_id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: proveedor_articulo proveedor_articulo_articulo_id_fkey; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.proveedor_articulo
    ADD CONSTRAINT proveedor_articulo_articulo_id_fkey FOREIGN KEY (articulo_id) REFERENCES proyecto.articulos(articulo_id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: proveedor_articulo proveedor_articulo_proveedor_id_fkey; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.proveedor_articulo
    ADD CONSTRAINT proveedor_articulo_proveedor_id_fkey FOREIGN KEY (proveedor_id) REFERENCES proyecto.proveedores(proveedor_id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: servicios servicios_empleado_id_fkey; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.servicios
    ADD CONSTRAINT servicios_empleado_id_fkey FOREIGN KEY (empleado_id) REFERENCES proyecto.empleados(empleado_id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: servicios servicios_motocicleta_id_fkey; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.servicios
    ADD CONSTRAINT servicios_motocicleta_id_fkey FOREIGN KEY (motocicleta_id) REFERENCES proyecto.motocicletas(motocicleta_id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: ventas ventas_cliente_id_fkey; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.ventas
    ADD CONSTRAINT ventas_cliente_id_fkey FOREIGN KEY (cliente_id) REFERENCES proyecto.clientes(cliente_id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- Name: ventas ventas_empleado_id_fkey; Type: FK CONSTRAINT; Schema: proyecto; Owner: postgres
--

ALTER TABLE ONLY proyecto.ventas
    ADD CONSTRAINT ventas_empleado_id_fkey FOREIGN KEY (empleado_id) REFERENCES proyecto.empleados(empleado_id) ON UPDATE CASCADE ON DELETE RESTRICT;


--
-- PostgreSQL database dump complete
--

\unrestrict jg0KiC6JzhHDWgVEiPPIxHcxlWQvAA4IdpkoTcKCWZzTXsRn79UvqiTazaidHkq

