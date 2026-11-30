from django.db import models


class Clientes(models.Model):
    cliente_id = models.BigAutoField(primary_key=True)
    nombre = models.CharField(max_length=100)
    apellido_paterno = models.CharField(max_length=100)
    apellido_materno = models.CharField(max_length=100, blank=True, null=True)
    telefono = models.CharField(max_length=20)
    rfc = models.CharField(max_length=13, unique=True, blank=True, null=True)
    correo = models.EmailField(max_length=150, unique=True, blank=True, null=True)
    direccion = models.CharField(max_length=255, blank=True, null=True)
    fecha_registro = models.DateTimeField(auto_now_add=True)

    class Meta:
        managed = False
        db_table = 'clientes'

    @property
    def nombre_completo(self):
        materno = f" {self.apellido_materno}" if self.apellido_materno else ""
        return f"{self.nombre} {self.apellido_paterno}{materno}"

    def __str__(self):
        return f"{self.nombre_completo} ({self.telefono})"


class Empleados(models.Model):
    empleado_id = models.BigAutoField(primary_key=True)
    nombre = models.CharField(max_length=100)
    apellido_paterno = models.CharField(max_length=100)
    apellido_materno = models.CharField(max_length=100, blank=True, null=True)
    puesto = models.CharField(max_length=80)
    nss = models.CharField(max_length=20, unique=True, blank=True, null=True)
    telefono = models.CharField(max_length=20, blank=True, null=True)
    correo = models.EmailField(max_length=150, unique=True, blank=True, null=True)
    activo = models.BooleanField(default=True)

    class Meta:
        managed = False
        db_table = 'empleados'

    @property
    def nombre_completo(self):
        materno = f" {self.apellido_materno}" if self.apellido_materno else ""
        return f"{self.nombre} {self.apellido_paterno}{materno}"

    def __str__(self):
        return f"{self.nombre_completo} — {self.puesto}"


class Motocicletas(models.Model):
    motocicleta_id = models.BigAutoField(primary_key=True)
    numero_serie = models.CharField(max_length=50, unique=True)
    marca = models.CharField(max_length=50, default='Italika')
    modelo = models.CharField(max_length=80)
    version = models.CharField(max_length=80, blank=True, null=True)
    anio = models.SmallIntegerField(blank=True, null=True)
    color = models.CharField(max_length=40, blank=True, null=True)
    placas = models.CharField(max_length=20, unique=True, blank=True, null=True)
    numero_motor = models.CharField(max_length=50, unique=True, blank=True, null=True)
    cliente = models.ForeignKey(
        Clientes, models.DO_NOTHING, db_column='cliente_id', related_name='motocicletas'
    )

    class Meta:
        managed = False
        db_table = 'motocicletas'

    def __str__(self):
        placas_txt = f" [{self.placas}]" if self.placas else ""
        return f"{self.marca} {self.modelo} ({self.anio or 'S/A'}){placas_txt}"


class Articulos(models.Model):
    UNIDADES = [
        ('PZ', 'Pieza (PZ)'),
        ('L', 'Litro (L)'),
        ('KG', 'Kilogramo (KG)'),
        ('JGO', 'Juego (JGO)'),
    ]
    articulo_id = models.BigAutoField(primary_key=True)
    sku = models.CharField(max_length=50, unique=True)
    nombre = models.CharField(max_length=150)
    descripcion = models.CharField(max_length=255, blank=True, null=True)
    categoria = models.CharField(max_length=80)
    unidad_medida = models.CharField(max_length=10, choices=UNIDADES, default='PZ')
    precio_venta = models.DecimalField(max_digits=12, decimal_places=2)
    costo_referencia = models.DecimalField(max_digits=12, decimal_places=2, default=0)
    existencia = models.IntegerField(default=0)
    stock_minimo = models.IntegerField(default=0)
    activo = models.BooleanField(default=True)

    class Meta:
        managed = False
        db_table = 'articulos'

    @property
    def bajo_stock(self):
        return self.existencia <= self.stock_minimo

    def __str__(self):
        return f"[{self.sku}] {self.nombre}"


class Proveedores(models.Model):
    proveedor_id = models.BigAutoField(primary_key=True)
    nombre = models.CharField(max_length=150)
    telefono = models.CharField(max_length=20)
    correo = models.EmailField(max_length=150, unique=True, blank=True, null=True)
    rfc = models.CharField(max_length=13, unique=True, blank=True, null=True)
    direccion = models.CharField(max_length=255, blank=True, null=True)
    activo = models.BooleanField(default=True)

    class Meta:
        managed = False
        db_table = 'proveedores'

    def __str__(self):
        return self.nombre


class ProveedorArticulo(models.Model):
    proveedor = models.ForeignKey(
        Proveedores, models.DO_NOTHING, db_column='proveedor_id', primary_key=True
    )
    articulo = models.ForeignKey(
        Articulos, models.DO_NOTHING, db_column='articulo_id'
    )
    codigo_proveedor = models.CharField(max_length=80, blank=True, null=True)
    costo_ultima_compra = models.DecimalField(max_digits=12, decimal_places=2, blank=True, null=True)

    class Meta:
        managed = False
        db_table = 'proveedor_articulo'
        unique_together = (('proveedor', 'articulo'),)


class Servicios(models.Model):
    ESTADOS = [
        ('RECIBIDO', 'Recibido en Taller'),
        ('DIAGNOSTICO', 'En Diagnóstico'),
        ('EN_REPARACION', 'En Reparación'),
        ('TERMINADO', 'Terminado / Listo'),
        ('ENTREGADO', 'Entregado al Cliente'),
        ('CANCELADO', 'Cancelado'),
    ]
    servicio_id = models.BigAutoField(primary_key=True)
    motocicleta = models.ForeignKey(
        Motocicletas, models.DO_NOTHING, db_column='motocicleta_id', related_name='servicios'
    )
    empleado = models.ForeignKey(Empleados, models.DO_NOTHING, db_column='empleado_id')
    fecha_ingreso = models.DateTimeField(auto_now_add=True)
    fecha_salida = models.DateTimeField(blank=True, null=True)
    tipo_servicio = models.CharField(max_length=100)
    descripcion = models.CharField(max_length=500)
    estado = models.CharField(max_length=20, choices=ESTADOS, default='RECIBIDO')
    costo_mano_obra = models.DecimalField(max_digits=12, decimal_places=2, default=0)

    class Meta:
        managed = False
        db_table = 'servicios'

    def __str__(self):
        return f"OS #{self.servicio_id} — {self.motocicleta.modelo}"


class Diagnosticos(models.Model):
    diagnostico_id = models.BigAutoField(primary_key=True)
    servicio = models.ForeignKey(
        Servicios, models.DO_NOTHING, db_column='servicio_id', related_name='diagnosticos'
    )
    falla_detectada = models.CharField(max_length=500)
    recomendaciones = models.CharField(max_length=500)
    fecha_diagnostico = models.DateTimeField(auto_now_add=True)
    empleado = models.ForeignKey(
        Empleados, models.DO_NOTHING, db_column='empleado_id', blank=True, null=True
    )

    class Meta:
        managed = False
        db_table = 'diagnosticos'


class Ventas(models.Model):
    ESTADOS = [
        ('BORRADOR', 'Borrador / Cotización'),
        ('CONFIRMADA', 'Confirmada'),
        ('CANCELADA', 'Cancelada'),
    ]
    venta_id = models.BigAutoField(primary_key=True)
    cliente = models.ForeignKey(
        Clientes, models.DO_NOTHING, db_column='cliente_id', blank=True, null=True, related_name='ventas'
    )
    empleado = models.ForeignKey(Empleados, models.DO_NOTHING, db_column='empleado_id')
    fecha_venta = models.DateTimeField(auto_now_add=True)
    estado = models.CharField(max_length=20, choices=ESTADOS, default='BORRADOR')
    total = models.DecimalField(max_digits=12, decimal_places=2, default=0)
    observaciones = models.CharField(max_length=255, blank=True, null=True)

    class Meta:
        managed = False
        db_table = 'ventas'
        
    def __str__(self):
        cliente_txt = self.cliente.nombre_completo if self.cliente else "Público General"
        return f"Venta #{self.venta_id} — {cliente_txt} (${self.total:,.2f})"    


class DetalleVenta(models.Model):
    detalle_venta_id = models.BigAutoField(primary_key=True)
    venta = models.ForeignKey(
        Ventas, models.DO_NOTHING, db_column='venta_id', related_name='detalles'
    )
    articulo = models.ForeignKey(Articulos, models.DO_NOTHING, db_column='articulo_id')
    cantidad = models.IntegerField()
    precio_unitario = models.DecimalField(max_digits=12, decimal_places=2)

    class Meta:
        managed = False
        db_table = 'detalle_venta'
        unique_together = (('venta', 'articulo'),)

    @property
    def subtotal(self):
        return self.cantidad * self.precio_unitario


class Compras(models.Model):
    ESTADOS = [
        ('BORRADOR', 'Borrador / Orden Pendiente'),
        ('RECIBIDA', 'Recibida en Almacén'),
        ('CANCELADA', 'Cancelada'),
    ]
    compra_id = models.BigAutoField(primary_key=True)
    proveedor = models.ForeignKey(
        Proveedores, models.DO_NOTHING, db_column='proveedor_id', related_name='compras'
    )
    empleado = models.ForeignKey(Empleados, models.DO_NOTHING, db_column='empleado_id')
    fecha_compra = models.DateTimeField(auto_now_add=True)
    estado = models.CharField(max_length=20, choices=ESTADOS, default='BORRADOR')
    total = models.DecimalField(max_digits=12, decimal_places=2, default=0)
    observaciones = models.CharField(max_length=255, blank=True, null=True)

    class Meta:
        managed = False
        db_table = 'compras'

    def __str__(self):
        return f"Compra #{self.compra_id} — {self.proveedor.nombre} (${self.total:,.2f})"


class DetalleCompra(models.Model):
    detalle_compra_id = models.BigAutoField(primary_key=True)
    compra = models.ForeignKey(
        Compras, models.DO_NOTHING, db_column='compra_id', related_name='detalles'
    )
    articulo = models.ForeignKey(Articulos, models.DO_NOTHING, db_column='articulo_id')
    cantidad = models.IntegerField()
    costo_unitario = models.DecimalField(max_digits=12, decimal_places=2)

    class Meta:
        managed = False
        db_table = 'detalle_compra'
        unique_together = (('compra', 'articulo'),)

    @property
    def subtotal(self):
        return self.cantidad * self.costo_unitario


class Pagos(models.Model):
    METODOS = [
        ('EFECTIVO', 'Efectivo'),
        ('TARJETA', 'Tarjeta Débito/Crédito'),
        ('TRANSFERENCIA', 'Transferencia SPEI'),
        ('DEPOSITO', 'Depósito Bancario'),
    ]
    pago_id = models.BigAutoField(primary_key=True)
    venta = models.ForeignKey(
        Ventas, models.DO_NOTHING, db_column='venta_id', blank=True, null=True, related_name='pagos'
    )
    servicio = models.ForeignKey(
        Servicios, models.DO_NOTHING, db_column='servicio_id', blank=True, null=True, related_name='pagos'
    )
    fecha_pago = models.DateTimeField(auto_now_add=True)
    importe = models.DecimalField(max_digits=12, decimal_places=2)
    metodo_pago = models.CharField(max_length=20, choices=METODOS)
    referencia = models.CharField(max_length=100, blank=True, null=True)

    class Meta:
        managed = False
        db_table = 'pagos'


class MovimientosInventario(models.Model):
    TIPOS = [
        ('ENTRADA_COMPRA', 'Entrada por Compra'),
        ('SALIDA_VENTA', 'Salida por Venta'),
        ('AJUSTE_ENTRADA', 'Ajuste Manual (Entrada)'),
        ('AJUSTE_SALIDA', 'Ajuste Manual (Salida)'),
    ]
    movimiento_id = models.BigAutoField(primary_key=True)
    articulo = models.ForeignKey(Articulos, models.DO_NOTHING, db_column='articulo_id')
    fecha_movimiento = models.DateTimeField(auto_now_add=True)
    tipo = models.CharField(max_length=30, choices=TIPOS)
    cantidad = models.IntegerField()
    compra = models.ForeignKey(Compras, models.DO_NOTHING, db_column='compra_id', blank=True, null=True)
    venta = models.ForeignKey(Ventas, models.DO_NOTHING, db_column='venta_id', blank=True, null=True)
    observaciones = models.CharField(max_length=255, blank=True, null=True)

    class Meta:
        managed = False
        db_table = 'movimientos_inventario'