import json
from decimal import Decimal, InvalidOperation
from django.http import JsonResponse
from django.db.models import Q
from django.shortcuts import render, redirect, get_object_or_404
from django.contrib import messages
from django.db import connection, transaction, DatabaseError, IntegrityError
from django.utils import timezone

from .models import (
    Clientes, Empleados, Motocicletas, Articulos, Proveedores,
    ProveedorArticulo, Servicios, Diagnosticos, Ventas,
    Compras, Pagos, MovimientosInventario
)
from .forms import (
    ClienteForm, EmpleadoForm, MotocicletaForm, ArticuloForm,
    ProveedorForm, ServicioForm, DiagnosticoForm, PagoForm, AjusteInventarioForm
)
from .servicios.consultas import (
    obtener_resumen_dashboard,
    calcular_estado_cuenta_venta,
    calcular_estado_cuenta_servicio,
    busqueda_global_taller,
)
from .servicios.operaciones import (
    ejecutar_registro_venta,
    ejecutar_confirmacion_venta,
    ejecutar_registro_compra,
    ejecutar_recepcion_compra,
    ejecutar_ajuste_inventario,
)


# ==========================================
# DASHBOARD Y BÚSQUEDA GLOBAL
# ==========================================
def inicio(request):
    contexto = obtener_resumen_dashboard()
    contexto['seccion'] = 'inicio'
    return render(request, 'taller/inicio.html', contexto)


def buscar(request):
    q = request.GET.get('q', '')
    resultados = busqueda_global_taller(q)
    resultados['q'] = q
    resultados['seccion'] = 'inicio'
    return render(request, 'taller/buscar.html', resultados)

def _parsear_asociaciones_costo(post_data, chk_name, prefijo_costo):
    """
    Lee checkboxes marcados (ej. 'proveedor_chk[]') y su costo opcional
    (ej. 'costo_proveedor_<id>'), devolviendo [(id_int, Decimal | None), ...].
    """
    ids_raw = post_data.getlist(chk_name)
    asociaciones = []
    vistos = set()

    for raw_id in ids_raw:
        item_id = int(raw_id)
        if item_id in vistos:
            continue
        vistos.add(item_id)

        raw_costo = (post_data.get(f'{prefijo_costo}{item_id}') or '').strip()
        if raw_costo == '':
            costo_val = None
        else:
            costo_val = Decimal(raw_costo)
            if costo_val < Decimal('0.00'):
                raise ValueError('Los costos por proveedor no pueden ser negativos.')

        asociaciones.append((item_id, costo_val))

    return asociaciones


def _obtener_filas_proveedores_articulo(articulo_id=None, post_data=None):
    """Construye la lista de proveedores con estado marcado y costo para articulo_form.html."""
    vinculados = {}
    if articulo_id:
        with connection.cursor() as cur:
            cur.execute("""
                SELECT proveedor_id, costo_ultima_compra
                FROM proyecto.proveedor_articulo
                WHERE articulo_id = %s
            """, [articulo_id])
            for pid, costo in cur.fetchall():
                vinculados[pid] = f"{Decimal(costo):.2f}" if costo is not None else ''

    if post_data is not None:
        marcados = {int(x) for x in post_data.getlist('proveedor_chk[]')}
    else:
        marcados = set(vinculados.keys())

    proveedores_qs = Proveedores.objects.filter(
        Q(activo=True) | Q(proveedor_id__in=marcados)
    ).order_by('nombre')

    filas = []
    for p in proveedores_qs:
        if post_data is not None:
            costo_str = (post_data.get(f'costo_proveedor_{p.proveedor_id}') or '').strip()
        else:
            costo_str = vinculados.get(p.proveedor_id, '')
        filas.append({
            'id': p.proveedor_id,
            'nombre': p.nombre,
            'rfc': p.rfc or '',
            'activo': p.activo,
            'seleccionado': p.proveedor_id in marcados,
            'costo': costo_str,
        })
    return filas


def _obtener_filas_articulos_proveedor(proveedor_id=None, post_data=None):
    """Construye la lista de artículos con estado marcado y costo para proveedor_form.html."""
    vinculados = {}
    if proveedor_id:
        with connection.cursor() as cur:
            cur.execute("""
                SELECT articulo_id, costo_ultima_compra
                FROM proyecto.proveedor_articulo
                WHERE proveedor_id = %s
            """, [proveedor_id])
            for aid, costo in cur.fetchall():
                vinculados[aid] = f"{Decimal(costo):.2f}" if costo is not None else ''

    if post_data is not None:
        marcados = {int(x) for x in post_data.getlist('articulo_chk[]')}
    else:
        marcados = set(vinculados.keys())

    articulos_qs = Articulos.objects.filter(
        Q(activo=True) | Q(articulo_id__in=marcados)
    ).order_by('nombre')

    filas = []
    for a in articulos_qs:
        if post_data is not None:
            costo_str = (post_data.get(f'costo_articulo_{a.articulo_id}') or '').strip()
        else:
            costo_str = vinculados.get(a.articulo_id, '')
        filas.append({
            'id': a.articulo_id,
            'sku': a.sku,
            'nombre': a.nombre,
            'categoria': a.categoria,
            'costo_referencia': f"{a.costo_referencia:.2f}",
            'seleccionado': a.articulo_id in marcados,
            'costo': costo_str,
        })
    return filas


def registrar_articulo(request):
    es_ajax = request.headers.get('X-Requested-With') == 'XMLHttpRequest'

    if request.method == 'POST':
        form = ArticuloForm(request.POST)
        if form.is_valid():
            try:
                asociaciones = _parsear_asociaciones_costo(
                    request.POST, 'proveedor_chk[]', 'costo_proveedor_'
                )
                with transaction.atomic():
                    art = form.save()
                    if asociaciones:
                        with connection.cursor() as cur:
                            for pid, costo_val in asociaciones:
                                cur.execute("""
                                    INSERT INTO proyecto.proveedor_articulo
                                        (proveedor_id, articulo_id, costo_ultima_compra)
                                    VALUES (%s, %s, %s)
                                    ON CONFLICT (proveedor_id, articulo_id)
                                    DO UPDATE SET costo_ultima_compra = EXCLUDED.costo_ultima_compra
                                """, [pid, art.articulo_id, costo_val])

                if es_ajax:
                    return JsonResponse({
                        'ok': True,
                        'articulo': {
                            'id': art.articulo_id,
                            'sku': art.sku,
                            'nombre': art.nombre,
                            'categoria': art.categoria,
                            'costo_referencia': f"{art.costo_referencia:.2f}",
                        }
                    })

                messages.success(
                    request,
                    f'Refacción [{art.sku}] registrada con {len(asociaciones)} proveedor(es) vinculado(s).'
                )
                return redirect('lista_articulos')

            except (ValueError, InvalidOperation) as err:
                if es_ajax:
                    return JsonResponse({'ok': False, 'error_general': str(err)}, status=400)
                messages.error(request, str(err))
            except IntegrityError:
                if es_ajax:
                    return JsonResponse({'ok': False, 'error_general': 'El SKU ingresado ya existe.'}, status=400)
                messages.error(request, 'El SKU ingresado ya existe en el catálogo.')
        elif es_ajax:
            return JsonResponse({'ok': False, 'errors': form.errors}, status=400)
    else:
        form = ArticuloForm()

    filas_proveedores = _obtener_filas_proveedores_articulo(
        post_data=request.POST if request.method == 'POST' else None
    )
    return render(request, 'taller/formularios/articulo_form.html', {
        'formulario': form,
        'titulo': 'Registrar Refacción / Artículo',
        'filas_proveedores': filas_proveedores,
        'seccion': 'articulos',
    })


def editar_articulo(request, articulo_id):
    articulo = get_object_or_404(Articulos, articulo_id=articulo_id)

    if request.method == 'POST':
        form = ArticuloForm(request.POST, instance=articulo)
        if form.is_valid():
            try:
                asociaciones = _parsear_asociaciones_costo(
                    request.POST, 'proveedor_chk[]', 'costo_proveedor_'
                )
                ids_nuevos = [pid for pid, _ in asociaciones]

                with transaction.atomic():
                    art = form.save()
                    with connection.cursor() as cur:
                        if ids_nuevos:
                            cur.execute("""
                                DELETE FROM proyecto.proveedor_articulo
                                WHERE articulo_id = %s AND NOT (proveedor_id = ANY(%s))
                            """, [art.articulo_id, ids_nuevos])
                        else:
                            cur.execute("""
                                DELETE FROM proyecto.proveedor_articulo
                                WHERE articulo_id = %s
                            """, [art.articulo_id])

                        for pid, costo_val in asociaciones:
                            cur.execute("""
                                INSERT INTO proyecto.proveedor_articulo
                                    (proveedor_id, articulo_id, costo_ultima_compra)
                                VALUES (%s, %s, %s)
                                ON CONFLICT (proveedor_id, articulo_id)
                                DO UPDATE SET costo_ultima_compra = EXCLUDED.costo_ultima_compra
                            """, [pid, art.articulo_id, costo_val])

                messages.success(request, f'Artículo [{articulo.sku}] y sus proveedores fueron actualizados.')
                return redirect('lista_articulos')
            except (ValueError, InvalidOperation) as err:
                messages.error(request, str(err))
            except IntegrityError:
                messages.error(request, 'Conflicto de SKU duplicado.')
    else:
        form = ArticuloForm(instance=articulo)

    filas_proveedores = _obtener_filas_proveedores_articulo(
        articulo_id=articulo.articulo_id,
        post_data=request.POST if request.method == 'POST' else None
    )
    return render(request, 'taller/formularios/articulo_form.html', {
        'formulario': form,
        'titulo': f'Editar Refacción [{articulo.sku}]',
        'filas_proveedores': filas_proveedores,
        'seccion': 'articulos',
    })


def registrar_proveedor(request):
    if request.method == 'POST':
        form = ProveedorForm(request.POST)
        if form.is_valid():
            try:
                asociaciones = _parsear_asociaciones_costo(
                    request.POST, 'articulo_chk[]', 'costo_articulo_'
                )
                if not asociaciones:
                    raise ValueError('Debes marcar al menos un producto que surta este proveedor.')

                with transaction.atomic():
                    prov = form.save()
                    with connection.cursor() as cur:
                        for art_id, costo_val in asociaciones:
                            cur.execute("""
                                INSERT INTO proyecto.proveedor_articulo
                                    (proveedor_id, articulo_id, costo_ultima_compra)
                                VALUES (%s, %s, %s)
                                ON CONFLICT (proveedor_id, articulo_id)
                                DO UPDATE SET costo_ultima_compra = EXCLUDED.costo_ultima_compra
                            """, [prov.proveedor_id, art_id, costo_val])

                messages.success(
                    request,
                    f'Proveedor "{prov.nombre}" registrado con {len(asociaciones)} producto(s).'
                )
                return redirect('lista_proveedores')
            except (ValueError, InvalidOperation) as err:
                messages.error(request, str(err))
            except IntegrityError:
                messages.error(request, 'RFC o correo ya asignado a otro proveedor.')
    else:
        form = ProveedorForm()

    filas_articulos = _obtener_filas_articulos_proveedor(
        post_data=request.POST if request.method == 'POST' else None
    )
    return render(request, 'taller/formularios/proveedor_form.html', {
        'formulario': form,
        'titulo': 'Registrar Proveedor de Refacciones',
        'filas_articulos': filas_articulos,
        'articulo_modal_form': ArticuloForm(),
        'seccion': 'compras',
    })


def editar_proveedor(request, proveedor_id):
    proveedor = get_object_or_404(Proveedores, proveedor_id=proveedor_id)

    if request.method == 'POST':
        form = ProveedorForm(request.POST, instance=proveedor)
        if form.is_valid():
            try:
                asociaciones = _parsear_asociaciones_costo(
                    request.POST, 'articulo_chk[]', 'costo_articulo_'
                )
                if not asociaciones:
                    raise ValueError('Debes mantener al menos un producto asignado a este proveedor.')

                ids_nuevos = [art_id for art_id, _ in asociaciones]
                with transaction.atomic():
                    prov = form.save()
                    with connection.cursor() as cur:
                        cur.execute("""
                            DELETE FROM proyecto.proveedor_articulo
                            WHERE proveedor_id = %s AND NOT (articulo_id = ANY(%s))
                        """, [prov.proveedor_id, ids_nuevos])

                        for art_id, costo_val in asociaciones:
                            cur.execute("""
                                INSERT INTO proyecto.proveedor_articulo
                                    (proveedor_id, articulo_id, costo_ultima_compra)
                                VALUES (%s, %s, %s)
                                ON CONFLICT (proveedor_id, articulo_id)
                                DO UPDATE SET costo_ultima_compra = EXCLUDED.costo_ultima_compra
                            """, [prov.proveedor_id, art_id, costo_val])

                messages.success(
                    request,
                    f'Proveedor "{prov.nombre}" actualizado con {len(asociaciones)} producto(s).'
                )
                return redirect('lista_proveedores')
            except (ValueError, InvalidOperation) as err:
                messages.error(request, str(err))
            except IntegrityError:
                messages.error(request, 'RFC o correo ya asignado a otro proveedor.')
    else:
        form = ProveedorForm(instance=proveedor)

    filas_articulos = _obtener_filas_articulos_proveedor(
        proveedor_id=proveedor.proveedor_id,
        post_data=request.POST if request.method == 'POST' else None
    )
    return render(request, 'taller/formularios/proveedor_form.html', {
        'formulario': form,
        'titulo': f'Editar Proveedor: {proveedor.nombre}',
        'filas_articulos': filas_articulos,
        'articulo_modal_form': ArticuloForm(),
        'seccion': 'compras',
    })
# ==========================================
# CLIENTES Y MOTOCICLETAS
# ==========================================
def lista_clientes(request):
    clientes = Clientes.objects.all().order_by('-cliente_id')
    return render(request, 'taller/clientes.html', {'clientes': clientes, 'seccion': 'clientes'})


def registrar_cliente(request):
    if request.method == 'POST':
        form = ClienteForm(request.POST)
        if form.is_valid():
            try:
                cliente = form.save()
                messages.success(request, f'Cliente {cliente.nombre_completo} registrado correctamente.')
                return redirect('detalle_cliente', cliente_id=cliente.cliente_id)
            except IntegrityError:
                messages.error(request, 'El RFC o correo electrónico ya está registrado en otro cliente.')
    else:
        form = ClienteForm()
    return render(request, 'taller/formularios/cliente_form.html', {
        'formulario': form,
        'titulo': 'Registrar Nuevo Cliente',
        'seccion': 'clientes',
    })


def detalle_cliente(request, cliente_id):
    cliente = get_object_or_404(Clientes, cliente_id=cliente_id)
    motos = cliente.motocicletas.all()
    ventas = cliente.ventas.select_related('empleado').order_by('-fecha_venta')
    servicios = Servicios.objects.filter(motocicleta__cliente=cliente).select_related('motocicleta', 'empleado').order_by('-fecha_ingreso')
    return render(request, 'taller/detalles/cliente_detalle.html', {
        'cliente': cliente,
        'motocicletas': motos,
        'ventas': ventas,
        'servicios': servicios,
        'seccion': 'clientes',
    })


def lista_motocicletas(request):
    motos = Motocicletas.objects.select_related('cliente').order_by('-motocicleta_id')
    return render(request, 'taller/motocicletas.html', {'motocicletas': motos, 'seccion': 'motocicletas'})


def registrar_motocicleta(request):
    initial = {}
    if request.GET.get('cliente_id'):
        initial['cliente'] = request.GET.get('cliente_id')

    if request.method == 'POST':
        form = MotocicletaForm(request.POST)
        if form.is_valid():
            try:
                moto = form.save()
                messages.success(request, f'Motocicleta {moto.modelo} (Serie: {moto.numero_serie}) registrada.')
                return redirect('detalle_motocicleta', motocicleta_id=moto.motocicleta_id)
            except IntegrityError:
                messages.error(request, 'Número de serie, placas o número de motor duplicados en la base de datos.')
    else:
        form = MotocicletaForm(initial=initial)
    return render(request, 'taller/formularios/motocicleta_form.html', {
        'formulario': form,
        'titulo': 'Registrar Motocicleta',
        'seccion': 'motocicletas',
    })


def detalle_motocicleta(request, motocicleta_id):
    moto = get_object_or_404(Motocicletas.objects.select_related('cliente'), motocicleta_id=motocicleta_id)
    servicios = moto.servicios.select_related('empleado').prefetch_related('diagnosticos').order_by('-fecha_ingreso')
    return render(request, 'taller/detalles/motocicleta_detalle.html', {
        'moto': moto,
        'servicios': servicios,
        'seccion': 'motocicletas',
    })


# ==========================================
# REFACCIONES, PROVEEDORES E INVENTARIO
# ==========================================
def lista_articulos(request):
    articulos = Articulos.objects.all().order_by('categoria', 'nombre')
    return render(request, 'taller/articulos.html', {'articulos': articulos, 'seccion': 'articulos'})








def movimientos_inventario(request):
    if request.method == 'POST':
        form = AjusteInventarioForm(request.POST)
        if form.is_valid():
            try:
                ejecutar_ajuste_inventario(
                    articulo_id=form.cleaned_data['articulo'].articulo_id,
                    tipo=form.cleaned_data['tipo'],
                    cantidad=form.cleaned_data['cantidad'],
                    observaciones=form.cleaned_data['observaciones'],
                )
                messages.success(request, 'Ajuste de inventario aplicado y registrado en el kardex.')
                return redirect('movimientos_inventario')
            except (ValueError, DatabaseError) as err:
                messages.error(request, str(err))
    else:
        form = AjusteInventarioForm()

    movimientos = MovimientosInventario.objects.select_related(
        'articulo', 'compra', 'venta'
    ).order_by('-fecha_movimiento')[:150]

    return render(request, 'taller/inventario.html', {
        'movimientos': movimientos,
        'form_ajuste': form,
        'seccion': 'articulos',
    })


def lista_proveedores(request):
    proveedores = Proveedores.objects.all().order_by('nombre')
    return render(request, 'taller/proveedores.html', {'proveedores': proveedores, 'seccion': 'compras'})







def lista_empleados(request):
    empleados = Empleados.objects.all().order_by('-activo', 'nombre')
    return render(request, 'taller/empleados.html', {'empleados': empleados, 'seccion': 'inicio'})


def registrar_empleado(request):
    if request.method == 'POST':
        form = EmpleadoForm(request.POST)
        if form.is_valid():
            try:
                emp = form.save()
                messages.success(request, f'Empleado {emp.nombre_completo} registrado.')
                return redirect('lista_empleados')
            except IntegrityError:
                messages.error(request, 'NSS o correo duplicado.')
    else:
        form = EmpleadoForm()
    return render(request, 'taller/formularios/empleado_form.html', {
        'formulario': form,
        'titulo': 'Registrar Personal del Taller',
        'seccion': 'inicio',
    })


# ==========================================
# SERVICIOS DE TALLER Y DIAGNÓSTICOS
# ==========================================
def lista_servicios(request):
    servicios = Servicios.objects.select_related(
        'motocicleta', 'motocicleta__cliente', 'empleado'
    ).order_by('-fecha_ingreso')
    return render(request, 'taller/servicios.html', {'servicios': servicios, 'seccion': 'servicios'})


def registrar_servicio(request):
    initial = {}
    if request.GET.get('motocicleta_id'):
        initial['motocicleta'] = request.GET.get('motocicleta_id')

    if request.method == 'POST':
        form = ServicioForm(request.POST)
        if form.is_valid():
            servicio = form.save()
            messages.success(request, f'Orden de Servicio #{servicio.servicio_id} abierta.')
            return redirect('detalle_servicio', servicio_id=servicio.servicio_id)
    else:
        form = ServicioForm(initial=initial)
    return render(request, 'taller/formularios/servicio_form.html', {
        'formulario': form,
        'titulo': 'Nueva Orden de Servicio (Recepción de Moto)',
        'seccion': 'servicios',
    })


def detalle_servicio(request, servicio_id):
    servicio = get_object_or_404(
        Servicios.objects.select_related('motocicleta', 'motocicleta__cliente', 'empleado'),
        servicio_id=servicio_id
    )
    diagnosticos = servicio.diagnosticos.select_related('empleado').order_by('-fecha_diagnostico')
    estado_cuenta = calcular_estado_cuenta_servicio(servicio)

    if request.method == 'POST':
        accion = request.POST.get('accion')
        if accion == 'agregar_diagnostico':
            diag_form = DiagnosticoForm(request.POST)
            if diag_form.is_valid():
                diag = diag_form.save(commit=False)
                diag.servicio = servicio
                diag.save()
                if servicio.estado == 'RECIBIDO':
                    servicio.estado = 'DIAGNOSTICO'
                    servicio.save(update_fields=['estado'])
                messages.success(request, 'Diagnóstico técnico registrado en la bitácora.')
                return redirect('detalle_servicio', servicio_id=servicio.servicio_id)
        elif accion == 'cambiar_estado':
            try:
                nuevo_estado = request.POST.get('estado')
                if nuevo_estado not in dict(Servicios.ESTADOS):
                    raise ValueError('El estado seleccionado no es válido.')

                costo_mo = request.POST.get('costo_mano_obra')
                if costo_mo is not None and costo_mo.strip() != '':
                    valor_mo = Decimal(costo_mo)
                    if valor_mo < Decimal('0.00'):
                        raise ValueError('El costo de mano de obra no puede ser negativo.')
                    if valor_mo < estado_cuenta['total_pagado']:
                        raise ValueError(
                            f"La mano de obra (${valor_mo:,.2f}) no puede ser menor a lo ya abonado (${estado_cuenta['total_pagado']:,.2f})."
                        )
                    servicio.costo_mano_obra = valor_mo

                servicio.estado = nuevo_estado
                if nuevo_estado in ('TERMINADO', 'ENTREGADO') and not servicio.fecha_salida:
                    servicio.fecha_salida = timezone.now()
                servicio.save()
                messages.success(request, f'Orden #{servicio.servicio_id} actualizada a {servicio.get_estado_display()}.')
            except (DatabaseError, ValueError, InvalidOperation) as err:
                messages.error(request, f'Error al actualizar servicio: {err}')
            return redirect('detalle_servicio', servicio_id=servicio.servicio_id)

    diag_form = DiagnosticoForm(initial={'empleado': servicio.empleado})
    return render(request, 'taller/detalles/servicio_detalle.html', {
        'servicio': servicio,
        'diagnosticos': diagnosticos,
        'diag_form': diag_form,
        'estados': Servicios.ESTADOS,
        'seccion': 'servicios',
        **estado_cuenta,
    })


# ==========================================
# VENTAS DE MOSTRADOR
# ==========================================
def lista_ventas(request):
    ventas = Ventas.objects.select_related('cliente', 'empleado').order_by('-fecha_venta')
    return render(request, 'taller/ventas.html', {'ventas': ventas, 'seccion': 'ventas'})


def registrar_venta(request):
    clientes = Clientes.objects.all().order_by('nombre', 'apellido_paterno')
    empleados = Empleados.objects.filter(activo=True).order_by('nombre')
    articulos = Articulos.objects.filter(activo=True, existencia__gt=0).order_by('nombre')

    if request.method == 'POST':
        cliente_id = request.POST.get('cliente') or None
        empleado_id = request.POST.get('empleado')
        observaciones = (request.POST.get('observaciones') or '').strip() or None
        confirmar_ahora = request.POST.get('confirmar_ahora') == '1'

        articulos_ids = request.POST.getlist('articulo[]')
        cantidades = request.POST.getlist('cantidad[]')

        if not empleado_id or not articulos_ids:
            messages.error(request, 'Selecciona el vendedor y al menos una refacción.')
            return redirect('registrar_venta')

        if len(set(articulos_ids)) != len(articulos_ids):
            messages.error(request, 'No repitas un artículo en varias filas; ajusta su cantidad.')
            return redirect('registrar_venta')

        try:
            lineas = [(int(a_id), int(c)) for a_id, c in zip(articulos_ids, cantidades)]
            if any(c <= 0 for _, c in lineas):
                raise ValueError('Todas las cantidades deben ser mayores a cero.')

            venta_id = ejecutar_registro_venta(
                cliente_id=int(cliente_id) if cliente_id else None,
                empleado_id=int(empleado_id),
                lineas=lineas,
                observaciones=observaciones,
                confirmar_ahora=confirmar_ahora,
            )
            if confirmar_ahora:
                messages.success(request, f'Venta #{venta_id} confirmada e inventario descontado.')
            else:
                messages.info(request, f'Venta #{venta_id} guardada en BORRADOR.')
            return redirect('detalle_venta', venta_id=venta_id)

        except (ValueError, DatabaseError) as err:
            messages.error(request, f'No se pudo registrar la venta: {err}')
            return redirect('registrar_venta')

    return render(request, 'taller/formularios/registrar_venta.html', {
        'clientes': clientes,
        'empleados': empleados,
        'articulos': articulos,
        'seccion': 'ventas',
    })


def detalle_venta(request, venta_id):
    venta = get_object_or_404(Ventas.objects.select_related('cliente', 'empleado'), venta_id=venta_id)
    detalles = venta.detalles.select_related('articulo')
    estado_cuenta = calcular_estado_cuenta_venta(venta)
    return render(request, 'taller/detalles/venta_detalle.html', {
        'venta': venta,
        'detalles': detalles,
        'seccion': 'ventas',
        **estado_cuenta,
    })


def confirmar_venta(request, venta_id):
    if request.method == 'POST':
        try:
            ejecutar_confirmacion_venta(venta_id)
            messages.success(request, f'Venta #{venta_id} confirmada. Existencias descontadas en almacén.')
        except DatabaseError as err:
            messages.error(request, f'PostgreSQL rechazó la confirmación: {err}')
    return redirect('detalle_venta', venta_id=venta_id)


def cancelar_venta(request, venta_id):
    venta = get_object_or_404(Ventas, venta_id=venta_id)
    if request.method == 'POST':
        try:
            venta.estado = 'CANCELADA'
            venta.save(update_fields=['estado'])
            messages.warning(request, f'Venta #{venta_id} cancelada.')
        except DatabaseError as err:
            messages.error(request, f'No se pudo cancelar: {err}')
    return redirect('detalle_venta', venta_id=venta_id)


# ==========================================
# COMPRAS A PROVEEDORES
# ==========================================
def lista_compras(request):
    compras = Compras.objects.select_related('proveedor', 'empleado').order_by('-fecha_compra')
    return render(request, 'taller/compras.html', {'compras': compras, 'seccion': 'compras'})


def registrar_compra(request):
    proveedores = Proveedores.objects.filter(activo=True).order_by('nombre')
    empleados = Empleados.objects.filter(activo=True).order_by('nombre')

    # Obtener relación proveedor -> artículos que surte
    catalogo_por_proveedor = {}
    with connection.cursor() as cur:
        cur.execute("""
            SELECT pa.proveedor_id, a.articulo_id, a.sku, a.nombre, COALESCE(a.costo_referencia, 0)
            FROM proyecto.proveedor_articulo pa
            INNER JOIN proyecto.articulos a ON a.articulo_id = pa.articulo_id
            WHERE a.activo = TRUE
            ORDER BY a.nombre
        """)
        for prov_id, art_id, sku, nombre, costo in cur.fetchall():
            catalogo_por_proveedor.setdefault(str(prov_id), []).append({
                'id': art_id,
                'sku': sku or '',
                'nombre': nombre,
                'costo': f"{Decimal(costo):.2f}",
            })

    if request.method == 'POST':
        proveedor_id = request.POST.get('proveedor_id')
        empleado_id = request.POST.get('empleado_id')
        observaciones = request.POST.get('observaciones', '')
        recibir_ahora = request.POST.get('recibir_ahora') == 'on'

        articulos_ids = request.POST.getlist('articulo_id[]')
        cantidades = request.POST.getlist('cantidad[]')
        costos = request.POST.getlist('costo_unitario[]')

        try:
            if not proveedor_id:
                raise ValueError('Debes seleccionar un proveedor.')

            permitidos = {item['id'] for item in catalogo_por_proveedor.get(str(proveedor_id), [])}
            if not permitidos:
                raise ValueError('El proveedor seleccionado no tiene productos asignados en su catálogo.')

            lineas = [(int(a), int(c), Decimal(p)) for a, c, p in zip(articulos_ids, cantidades, costos)]
            if not lineas:
                raise ValueError('Agrega al menos una línea de compra.')

            if any(a not in permitidos for a, _, _ in lineas):
                raise ValueError('Uno o más productos seleccionados no son surtidos por este proveedor.')
            if any(c <= 0 for _, c, _ in lineas):
                raise ValueError('Todas las cantidades deben ser mayores a cero.')
            if any(p <= Decimal('0.00') for _, _, p in lineas):
                raise ValueError('Todos los costos unitarios deben ser mayores a $0.00.')

            compra_id = ejecutar_registro_compra(
                proveedor_id=int(proveedor_id),
                empleado_id=int(empleado_id),
                lineas=lineas,
                observaciones=observaciones,
                recibir_ahora=recibir_ahora,
            )
            messages.success(request, f'Compra #{compra_id} registrada correctamente.')
            return redirect('detalle_compra', compra_id=compra_id)
        except (ValueError, InvalidOperation, DatabaseError) as err:
            messages.error(request, f'Error al registrar compra: {err}')
            return redirect('registrar_compra')

    return render(request, 'taller/formularios/registrar_compra.html', {
        'proveedores': proveedores,
        'empleados': empleados,
        'catalogo_proveedor_json': json.dumps(catalogo_por_proveedor),
        'seccion': 'compras',
    })


def detalle_compra(request, compra_id):
    compra = get_object_or_404(Compras.objects.select_related('proveedor', 'empleado'), compra_id=compra_id)
    detalles = compra.detalles.select_related('articulo')
    return render(request, 'taller/detalles/compra_detalle.html', {
        'compra': compra,
        'detalles': detalles,
        'seccion': 'compras',
    })


def recibir_compra(request, compra_id):
    if request.method == 'POST':
        try:
            ejecutar_recepcion_compra(compra_id)
            messages.success(request, f'Compra #{compra_id} recibida en almacén. Stock incrementado.')
        except DatabaseError as err:
            messages.error(request, f'Error al recibir mercancía: {err}')
    return redirect('detalle_compra', compra_id=compra_id)


# ==========================================
# PAGOS Y CAJA
# ==========================================
def lista_pagos(request):
    pagos = Pagos.objects.select_related(
        'venta', 'servicio', 'servicio__motocicleta'
    ).order_by('-fecha_pago')
    return render(request, 'taller/pagos.html', {'pagos': pagos, 'seccion': 'pagos'})


def registrar_pago(request):
    ventas_qs = Ventas.objects.filter(estado='CONFIRMADA').select_related('cliente').order_by('-venta_id')
    servicios_qs = (
        Servicios.objects.exclude(estado='CANCELADO')
        .select_related('motocicleta', 'motocicleta__cliente')
        .order_by('-servicio_id')
    )

    # Mapa de estados de cuenta para mostrar el saldo pendiente en tiempo real
    saldos_data = {'VENTA': {}, 'SERVICIO': {}}
    for v in ventas_qs:
        cta = calcular_estado_cuenta_venta(v)
        saldos_data['VENTA'][str(v.venta_id)] = {
            'total': float(v.total),
            'pagado': float(cta['total_pagado']),
            'saldo': float(cta['saldo_pendiente']),
        }

    for s in servicios_qs:
        cta = calcular_estado_cuenta_servicio(s)
        saldos_data['SERVICIO'][str(s.servicio_id)] = {
            'total': float(s.costo_mano_obra),
            'pagado': float(cta['total_pagado']),
            'saldo': float(cta['saldo_pendiente']),
        }

    initial = {}
    if request.GET.get('venta_id'):
        vid = request.GET.get('venta_id')
        initial['tipo_origen'] = 'VENTA'
        initial['venta'] = vid
        if vid in saldos_data['VENTA'] and saldos_data['VENTA'][vid]['saldo'] > 0:
            initial['importe'] = f"{saldos_data['VENTA'][vid]['saldo']:.2f}"
    elif request.GET.get('servicio_id'):
        sid = request.GET.get('servicio_id')
        initial['tipo_origen'] = 'SERVICIO'
        initial['servicio'] = sid
        if sid in saldos_data['SERVICIO'] and saldos_data['SERVICIO'][sid]['saldo'] > 0:
            initial['importe'] = f"{saldos_data['SERVICIO'][sid]['saldo']:.2f}"

    if request.method == 'POST':
        form = PagoForm(request.POST)
        form.fields['venta'].queryset = ventas_qs
        form.fields['servicio'].queryset = servicios_qs
        if form.is_valid():
            try:
                pago = form.save()
                messages.success(request, f'Pago #{pago.pago_id} por ${pago.importe:,.2f} registrado correctamente.')
                if pago.venta_id:
                    return redirect('detalle_venta', venta_id=pago.venta_id)
                return redirect('detalle_servicio', servicio_id=pago.servicio_id)
            except DatabaseError as err:
                messages.error(request, f'PostgreSQL rechazó el pago: {err}')
    else:
        form = PagoForm(initial=initial)
        form.fields['venta'].queryset = ventas_qs
        form.fields['servicio'].queryset = servicios_qs

    return render(request, 'taller/formularios/registrar_pago.html', {
        'formulario': form,
        'saldos_json': json.dumps(saldos_data),
        'seccion': 'pagos',
    })