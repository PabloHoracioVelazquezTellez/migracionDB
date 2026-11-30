from django.contrib import admin
from .models import (
    Clientes, Empleados, Motocicletas, Articulos, Proveedores,
    Servicios, Diagnosticos, Ventas, DetalleVenta,
    Compras, DetalleCompra, Pagos, MovimientosInventario
)

for modelo in [
    Clientes, Empleados, Motocicletas, Articulos, Proveedores,
    Servicios, Diagnosticos, Ventas, DetalleVenta,
    Compras, DetalleCompra, Pagos, MovimientosInventario
]:
    admin.site.register(modelo)