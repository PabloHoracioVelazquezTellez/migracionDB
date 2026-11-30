from decimal import Decimal
from django.db.models import Sum, F, Q
from taller.models import (
    Clientes, Motocicletas, Articulos, Servicios,
    Ventas, Compras, Pagos, MovimientosInventario
)


def obtener_resumen_dashboard():
    ventas_confirmadas = Ventas.objects.filter(estado='CONFIRMADA')
    total_ventas = ventas_confirmadas.aggregate(s=Sum('total'))['s'] or Decimal('0.00')
    total_recaudado = Pagos.objects.aggregate(s=Sum('importe'))['s'] or Decimal('0.00')

    servicios_activos = (
        Servicios.objects
        .exclude(estado__in=['ENTREGADO', 'CANCELADO'])
        .select_related('motocicleta', 'motocicleta__cliente', 'empleado')
        .order_by('-fecha_ingreso')
    )
    articulos_bajo_stock = (
        Articulos.objects
        .filter(activo=True, existencia__lte=F('stock_minimo'))
        .order_by('existencia', 'nombre')
    )
    ultimos_movimientos = (
        MovimientosInventario.objects
        .select_related('articulo')
        .order_by('-fecha_movimiento')[:8]
    )

    return {
        'total_ventas': total_ventas,
        'total_recaudado': total_recaudado,
        'conteo_motos': Motocicletas.objects.count(),
        'conteo_clientes': Clientes.objects.count(),
        'conteo_servicios_activos': servicios_activos.count(),
        'servicios_activos': servicios_activos[:6],
        'articulos_bajo_stock': articulos_bajo_stock[:6],
        'conteo_bajo_stock': articulos_bajo_stock.count(),
        'ultimos_movimientos': ultimos_movimientos,
    }


def calcular_estado_cuenta_venta(venta):
    pagos = venta.pagos.order_by('-fecha_pago')
    total_pagado = pagos.aggregate(s=Sum('importe'))['s'] or Decimal('0.00')
    saldo_pendiente = max(Decimal('0.00'), venta.total - total_pagado)
    return {
        'pagos': pagos,
        'total_pagado': total_pagado,
        'saldo_pendiente': saldo_pendiente,
    }


def calcular_estado_cuenta_servicio(servicio):
    pagos = servicio.pagos.order_by('-fecha_pago')
    total_pagado = pagos.aggregate(s=Sum('importe'))['s'] or Decimal('0.00')
    saldo_pendiente = max(Decimal('0.00'), servicio.costo_mano_obra - total_pagado)
    return {
        'pagos': pagos,
        'total_pagado': total_pagado,
        'saldo_pendiente': saldo_pendiente,
    }


def busqueda_global_taller(termino):
    q = (termino or '').strip()
    if not q:
        return {'clientes': [], 'motocicletas': [], 'articulos': [], 'servicios': []}

    clientes = Clientes.objects.filter(
        Q(nombre__icontains=q) |
        Q(apellido_paterno__icontains=q) |
        Q(telefono__icontains=q) |
        Q(rfc__icontains=q)
    )[:15]

    motocicletas = Motocicletas.objects.select_related('cliente').filter(
        Q(numero_serie__icontains=q) |
        Q(placas__icontains=q) |
        Q(modelo__icontains=q) |
        Q(numero_motor__icontains=q)
    )[:15]

    articulos = Articulos.objects.filter(
        Q(sku__icontains=q) |
        Q(nombre__icontains=q) |
        Q(categoria__icontains=q)
    )[:15]

    servicios = Servicios.objects.select_related('motocicleta', 'motocicleta__cliente').filter(
        Q(tipo_servicio__icontains=q) |
        Q(motocicleta__placas__icontains=q) |
        Q(motocicleta__numero_serie__icontains=q)
    )[:15]

    return {
        'clientes': clientes,
        'motocicletas': motocicletas,
        'articulos': articulos,
        'servicios': servicios,
    }