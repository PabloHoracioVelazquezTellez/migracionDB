from django.urls import path
from . import views

urlpatterns = [
    path('', views.inicio, name='inicio'),
    path('buscar/', views.buscar, name='buscar'),

    # Clientes
    path('clientes/', views.lista_clientes, name='lista_clientes'),
    path('clientes/registrar/', views.registrar_cliente, name='registrar_cliente'),
    path('clientes/<int:cliente_id>/', views.detalle_cliente, name='detalle_cliente'),

    # Motocicletas
    path('motocicletas/', views.lista_motocicletas, name='lista_motocicletas'),
    path('motocicletas/registrar/', views.registrar_motocicleta, name='registrar_motocicleta'),
    path('motocicletas/<int:motocicleta_id>/', views.detalle_motocicleta, name='detalle_motocicleta'),

    # Refacciones e Inventario
    path('articulos/', views.lista_articulos, name='lista_articulos'),
    path('articulos/registrar/', views.registrar_articulo, name='registrar_articulo'),
    path('articulos/editar/<int:articulo_id>/', views.editar_articulo, name='editar_articulo'),
    path('inventario/movimientos/', views.movimientos_inventario, name='movimientos_inventario'),

    # Proveedores y Empleados
    path('proveedores/', views.lista_proveedores, name='lista_proveedores'),
    path('proveedores/registrar/', views.registrar_proveedor, name='registrar_proveedor'),
    path('empleados/', views.lista_empleados, name='lista_empleados'),
    path('empleados/registrar/', views.registrar_empleado, name='registrar_empleado'),

    # Servicios de Taller y Diagnósticos
    path('servicios/', views.lista_servicios, name='lista_servicios'),
    path('servicios/registrar/', views.registrar_servicio, name='registrar_servicio'),
    path('servicios/<int:servicio_id>/', views.detalle_servicio, name='detalle_servicio'),

    # Ventas
    path('ventas/', views.lista_ventas, name='lista_ventas'),
    path('ventas/registrar/', views.registrar_venta, name='registrar_venta'),
    path('ventas/<int:venta_id>/', views.detalle_venta, name='detalle_venta'),
    path('ventas/<int:venta_id>/confirmar/', views.confirmar_venta, name='confirmar_venta'),
    path('ventas/<int:venta_id>/cancelar/', views.cancelar_venta, name='cancelar_venta'),

    # Compras
    path('compras/', views.lista_compras, name='lista_compras'),
    path('compras/registrar/', views.registrar_compra, name='registrar_compra'),
    path('compras/<int:compra_id>/', views.detalle_compra, name='detalle_compra'),
    path('compras/<int:compra_id>/recibir/', views.recibir_compra, name='recibir_compra'),

    # Pagos
    path('pagos/', views.lista_pagos, name='lista_pagos'),
    path('pagos/registrar/', views.registrar_pago, name='registrar_pago'),
]