import json
from decimal import Decimal
from django.db import connection, transaction
from django.utils import timezone
from taller.models import Articulos, Ventas, Compras, MovimientosInventario


def ejecutar_registro_venta(cliente_id, empleado_id, lineas, observaciones=None, confirmar_ahora=True):
    """
    1. Valida existencias antes de tocar la BD.
    2. Llama a proyecto.sp_registrar_venta (crea venta en BORRADOR y recalcula total).
    3. Si confirmar_ahora=True, llama a proyecto.sp_confirmar_venta (dispara trg_venta_inventario).
    """
    payload = []
    for art_id, cantidad in lineas:
        articulo = Articulos.objects.get(articulo_id=art_id, activo=True)
        if articulo.existencia < cantidad:
            raise ValueError(
                f'Existencias insuficientes para [{articulo.sku}] {articulo.nombre}. '
                f'Disponible: {articulo.existencia}, solicitado: {cantidad}.'
            )
        payload.append({
            'articulo_id': articulo.articulo_id,
            'cantidad': int(cantidad),
            'precio_unitario': str(articulo.precio_venta),
        })

    with transaction.atomic():
        with connection.cursor() as cursor:
            cursor.execute(
                "CALL proyecto.sp_registrar_venta(%s, %s, %s::jsonb, NULL)",
                [cliente_id, empleado_id, json.dumps(payload)]
            )
            venta_id = cursor.fetchone()[0]

            if observaciones:
                Ventas.objects.filter(venta_id=venta_id).update(observaciones=observaciones)

            if confirmar_ahora:
                cursor.execute("CALL proyecto.sp_confirmar_venta(%s)", [venta_id])

    return venta_id


def ejecutar_confirmacion_venta(venta_id):
    with transaction.atomic():
        with connection.cursor() as cursor:
            cursor.execute("CALL proyecto.sp_confirmar_venta(%s)", [venta_id])


def ejecutar_registro_compra(proveedor_id, empleado_id, lineas, observaciones=None, recibir_ahora=True):
    """
    1. Llama a proyecto.sp_registrar_compra (crea compra en BORRADOR y recalcula total).
    2. Si recibir_ahora=True, llama a proyecto.sp_recibir_compra (suma stock y actualiza costos).
    """
    payload = []
    for art_id, cantidad, costo_unitario in lineas:
        payload.append({
            'articulo_id': int(art_id),
            'cantidad': int(cantidad),
            'costo_unitario': str(Decimal(costo_unitario)),
        })

    with transaction.atomic():
        with connection.cursor() as cursor:
            cursor.execute(
                "CALL proyecto.sp_registrar_compra(%s, %s, %s::jsonb, NULL)",
                [proveedor_id, empleado_id, json.dumps(payload)]
            )
            compra_id = cursor.fetchone()[0]

            if observaciones:
                Compras.objects.filter(compra_id=compra_id).update(observaciones=observaciones)

            if recibir_ahora:
                cursor.execute("CALL proyecto.sp_recibir_compra(%s)", [compra_id])

    return compra_id


def ejecutar_recepcion_compra(compra_id):
    with transaction.atomic():
        with connection.cursor() as cursor:
            cursor.execute("CALL proyecto.sp_recibir_compra(%s)", [compra_id])


def ejecutar_ajuste_inventario(articulo_id, tipo, cantidad, observaciones):
    """
    Aplica AJUSTE_ENTRADA o AJUSTE_SALIDA cumpliendo ck_movimiento_origen
    (compra_id IS NULL AND venta_id IS NULL) y actualizando articulos.existencia.
    """
    if tipo not in ('AJUSTE_ENTRADA', 'AJUSTE_SALIDA'):
        raise ValueError('Tipo de ajuste no válido.')
    if cantidad <= 0:
        raise ValueError('La cantidad del ajuste debe ser mayor que cero.')

    with transaction.atomic():
        articulo = Articulos.objects.select_for_update().get(articulo_id=articulo_id)
        if tipo == 'AJUSTE_SALIDA':
            if articulo.existencia < cantidad:
                raise ValueError(
                    f'No puedes descontar {cantidad} unidades; stock actual: {articulo.existencia}.'
                )
            articulo.existencia -= cantidad
        else:
            articulo.existencia += cantidad

        articulo.save(update_fields=['existencia'])

        MovimientosInventario.objects.create(
            articulo=articulo,
            tipo=tipo,
            cantidad=cantidad,
            compra=None,
            venta=None,
            observaciones=observaciones or 'Ajuste manual desde panel web'
        )