from decimal import Decimal
from django import forms
from django.db import connection
from .models import (
    Clientes, Empleados, Motocicletas, Articulos,
    Proveedores, Servicios, Diagnosticos, Pagos
)
from .servicios.consultas import (
    calcular_estado_cuenta_venta,
    calcular_estado_cuenta_servicio,
)

import re
from django.core.exceptions import ValidationError
from django.core.validators import validate_email

class ClienteForm(forms.ModelForm):
    class Meta:
        model = Clientes
        fields = ['nombre', 'apellido_paterno', 'apellido_materno', 'telefono', 'rfc', 'correo', 'direccion']
        widgets = {
            'nombre': forms.TextInput(attrs={'class': 'form-control', 'placeholder': 'Nombre(s)'}),
            'apellido_paterno': forms.TextInput(attrs={'class': 'form-control', 'placeholder': 'Apellido paterno'}),
            'apellido_materno': forms.TextInput(attrs={'class': 'form-control', 'placeholder': 'Apellido materno (opcional)'}),
            'telefono': forms.TextInput(attrs={'class': 'form-control', 'placeholder': 'Mínimo 7 dígitos'}),
            'rfc': forms.TextInput(attrs={'class': 'form-control text-uppercase', 'placeholder': 'Opcional'}),
            'correo': forms.EmailInput(attrs={'class': 'form-control', 'placeholder': 'cliente@correo.com'}),
            'direccion': forms.TextInput(attrs={'class': 'form-control', 'placeholder': 'Calle, número, colonia'}),
        }

    def clean_telefono(self):
        tel = (self.cleaned_data.get('telefono') or '').strip()
        if len(tel) < 7:
            raise forms.ValidationError('El teléfono debe tener al menos 7 caracteres.')
        return tel

    def clean_correo(self):
        return (self.cleaned_data.get('correo') or '').strip() or None

    def clean_rfc(self):
        return (self.cleaned_data.get('rfc') or '').strip().upper() or None


class EmpleadoForm(forms.ModelForm):
    class Meta:
        model = Empleados
        fields = ['nombre', 'apellido_paterno', 'apellido_materno', 'puesto', 'nss', 'telefono', 'correo', 'activo']
        widgets = {
            'nombre': forms.TextInput(attrs={'class': 'form-control'}),
            'apellido_paterno': forms.TextInput(attrs={'class': 'form-control'}),
            'apellido_materno': forms.TextInput(attrs={'class': 'form-control'}),
            'puesto': forms.TextInput(attrs={'class': 'form-control', 'placeholder': 'Ej. Mecánico Certificado / Mostrador / Jefe de Taller'}),
            'nss': forms.TextInput(attrs={'class': 'form-control', 'placeholder': 'Opcional'}),
            'telefono': forms.TextInput(attrs={'class': 'form-control'}),
            'correo': forms.EmailInput(attrs={'class': 'form-control'}),
            'activo': forms.CheckboxInput(attrs={'class': 'form-check-input'}),
        }

    def clean_nss(self):
        return (self.cleaned_data.get('nss') or '').strip() or None

    def clean_correo(self):
        return (self.cleaned_data.get('correo') or '').strip() or None


class MotocicletaForm(forms.ModelForm):
    class Meta:
        model = Motocicletas
        fields = ['cliente', 'numero_serie', 'marca', 'modelo', 'version', 'anio', 'color', 'placas', 'numero_motor']
        widgets = {
            'cliente': forms.Select(attrs={'class': 'form-select'}),
            'numero_serie': forms.TextInput(attrs={'class': 'form-control text-uppercase', 'placeholder': 'VIN / Número de serie del cuadro'}),
            'marca': forms.TextInput(attrs={'class': 'form-control'}),
            'modelo': forms.TextInput(attrs={'class': 'form-control', 'placeholder': 'Ej. FT150, 250Z, Vort-X 300, DM200, WS150'}),
            'version': forms.TextInput(attrs={'class': 'form-control', 'placeholder': 'Ej. GTS, Grafito, Sport'}),
            'anio': forms.NumberInput(attrs={'class': 'form-control', 'min': 1950, 'max': 2100}),
            'color': forms.TextInput(attrs={'class': 'form-control'}),
            'placas': forms.TextInput(attrs={'class': 'form-control text-uppercase', 'placeholder': 'Opcional'}),
            'numero_motor': forms.TextInput(attrs={'class': 'form-control text-uppercase', 'placeholder': 'Opcional'}),
        }

    def clean_placas(self):
        return (self.cleaned_data.get('placas') or '').strip().upper() or None

    def clean_numero_motor(self):
        return (self.cleaned_data.get('numero_motor') or '').strip().upper() or None


class ArticuloForm(forms.ModelForm):
    class Meta:
        model = Articulos
        fields = [
            'sku', 'nombre', 'descripcion', 'categoria', 'unidad_medida',
            'precio_venta', 'costo_referencia', 'existencia', 'stock_minimo', 'activo'
        ]
        widgets = {
            'sku': forms.TextInput(attrs={'class': 'form-control text-uppercase', 'placeholder': 'Ej. REF-ITK-104'}),
            'nombre': forms.TextInput(attrs={'class': 'form-control', 'placeholder': 'Ej. Kit de Arrastre FT150'}),
            'descripcion': forms.TextInput(attrs={'class': 'form-control', 'placeholder': 'Modelos compatibles / especificaciones'}),
            'categoria': forms.TextInput(attrs={'class': 'form-control', 'placeholder': 'Lubricantes, Frenos, Motor, Arrastre, Eléctrico'}),
            'unidad_medida': forms.Select(attrs={'class': 'form-select'}),
            'precio_venta': forms.NumberInput(attrs={'class': 'form-control', 'step': '0.01', 'min': '0'}),
            'costo_referencia': forms.NumberInput(attrs={'class': 'form-control', 'step': '0.01', 'min': '0'}),
            'existencia': forms.NumberInput(attrs={'class': 'form-control', 'min': '0'}),
            'stock_minimo': forms.NumberInput(attrs={'class': 'form-control', 'min': '0'}),
            'activo': forms.CheckboxInput(attrs={'class': 'form-check-input'}),
        }

        def clean_precio_venta(self):
            precio = self.cleaned_data.get('precio_venta')
            if precio is None or precio <= Decimal('0.00'):
                raise forms.ValidationError('El precio de venta debe ser mayor a $0.00.')
            return precio
        


class ProveedorForm(forms.ModelForm):
    articulos = forms.ModelMultipleChoiceField(
        queryset=Articulos.objects.filter(activo=True).order_by('nombre'),
        required=True,
        label='Productos / Refacciones que surte *',
        widget=forms.SelectMultiple(attrs={
            'class': 'form-select',
            'id': 'id_articulos_proveedor',
            'size': '8',
            'required': 'required',
        }),
        error_messages={
            'required': 'Debes seleccionar al menos un producto que surta este proveedor.'
        }
    )

    class Meta:
        model = Proveedores
        fields = ['nombre', 'rfc', 'telefono', 'correo', 'activo']
        # ... tus widgets actuales ...

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        # Si se está editando un proveedor existente, preseleccionar sus artículos actuales
        if self.instance and self.instance.pk:
            with connection.cursor() as cur:
                cur.execute(
                    "SELECT articulo_id FROM proyecto.proveedor_articulo WHERE proveedor_id = %s",
                    [self.instance.pk]
                )
                ids_actuales = [row[0] for row in cur.fetchall()]
            self.fields['articulos'].initial = ids_actuales

    def clean_articulos(self):
        articulos = self.cleaned_data.get('articulos')
        if not articulos or articulos.count() == 0:
            raise forms.ValidationError('Es obligatorio asignar al menos un producto que surta el proveedor.')
        return articulos

    def clean_correo(self):
        return (self.cleaned_data.get('correo') or '').strip() or None

    def clean_rfc(self):
        return (self.cleaned_data.get('rfc') or '').strip().upper() or None


class ServicioForm(forms.ModelForm):
    class Meta:
        model = Servicios
        fields = ['motocicleta', 'empleado', 'tipo_servicio', 'descripcion', 'estado', 'costo_mano_obra']
        widgets = {
            'motocicleta': forms.Select(attrs={'class': 'form-select'}),
            'empleado': forms.Select(attrs={'class': 'form-select'}),
            'tipo_servicio': forms.TextInput(attrs={'class': 'form-control', 'placeholder': 'Ej. Servicio Preventivo 3,000 km / Ajuste de Carburador'}),
            'descripcion': forms.Textarea(attrs={'class': 'form-control', 'rows': 3, 'placeholder': 'Falla reportada por el cliente y condiciones de recepción'}),
            'estado': forms.Select(attrs={'class': 'form-select'}),
            'costo_mano_obra': forms.NumberInput(attrs={'class': 'form-control', 'step': '0.01', 'min': '0'}),
        }
    def clean_costo_mano_obra(self):
        costo = self.cleaned_data.get('costo_mano_obra')
        if costo is None or costo < Decimal('0.00'):
            raise forms.ValidationError('El costo de mano de obra no puede ser negativo.')
        return costo
    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self.fields['empleado'].queryset = Empleados.objects.filter(activo=True).order_by('nombre')


class DiagnosticoForm(forms.ModelForm):
    class Meta:
        model = Diagnosticos
        fields = ['empleado', 'falla_detectada', 'recomendaciones']
        widgets = {
            'empleado': forms.Select(attrs={'class': 'form-select'}),
            'falla_detectada': forms.Textarea(attrs={'class': 'form-control', 'rows': 2, 'placeholder': 'Diagnóstico técnico de la falla encontrada'}),
            'recomendaciones': forms.Textarea(attrs={'class': 'form-control', 'rows': 2, 'placeholder': 'Piezas a reemplazar y trabajo recomendado'}),
        }

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self.fields['empleado'].queryset = Empleados.objects.filter(activo=True).order_by('nombre')


class PagoForm(forms.ModelForm):
    ORIGENES = [
        ('VENTA', 'Venta de Refacciones / Mostrador'),
        ('SERVICIO', 'Orden de Servicio de Taller'),
    ]
    tipo_origen = forms.ChoiceField(
        choices=ORIGENES,
        widget=forms.Select(attrs={'class': 'form-select', 'id': 'id_tipo_origen'})
    )

    class Meta:
        model = Pagos
        fields = ['tipo_origen', 'venta', 'servicio', 'importe', 'metodo_pago', 'referencia']
        widgets = {
            'venta': forms.Select(attrs={'class': 'form-select', 'id': 'id_venta_select'}),
            'servicio': forms.Select(attrs={'class': 'form-select', 'id': 'id_servicio_select'}),
            'importe': forms.NumberInput(attrs={
                'class': 'form-control',
                'id': 'id_importe_pago',
                'step': '0.01',
                'min': '0.01',
                'placeholder': '0.00'
            }),
            'metodo_pago': forms.Select(attrs={'class': 'form-select'}),
            'referencia': forms.TextInput(attrs={
                'class': 'form-control',
                'placeholder': 'Folio voucher / autorización / referencia (opcional)'
            }),
        }

    def clean_importe(self):
        importe = self.cleaned_data.get('importe')
        if importe is None or importe <= Decimal('0.00'):
            raise forms.ValidationError('El importe del pago debe ser mayor a $0.00.')
        return importe

    def clean(self):
        cleaned = super().clean()
        origen = cleaned.get('tipo_origen')
        venta = cleaned.get('venta')
        servicio = cleaned.get('servicio')
        importe = cleaned.get('importe')

        if origen == 'VENTA':
            if not venta:
                self.add_error('venta', 'Debes seleccionar la venta a cobrar.')
                return cleaned
            cleaned['servicio'] = None

            if venta.estado != 'CONFIRMADA':
                self.add_error('venta', 'Solo se pueden cobrar ventas en estado CONFIRMADA.')
                return cleaned

            estado_cta = calcular_estado_cuenta_venta(venta)
            saldo = estado_cta['saldo_pendiente']

            if saldo <= Decimal('0.00'):
                self.add_error('venta', f'La Venta #{venta.venta_id} ya está liquidada al 100%.')
            elif importe and importe > saldo:
                self.add_error(
                    'importe',
                    f'El cobro (${importe:,.2f}) excede el saldo pendiente por liquidar (${saldo:,.2f}).'
                )

        elif origen == 'SERVICIO':
            if not servicio:
                self.add_error('servicio', 'Debes seleccionar la orden de servicio a cobrar.')
                return cleaned
            cleaned['venta'] = None

            if servicio.estado == 'CANCELADO':
                self.add_error('servicio', 'No se pueden registrar pagos en una orden cancelada.')
                return cleaned

            estado_cta = calcular_estado_cuenta_servicio(servicio)
            saldo = estado_cta['saldo_pendiente']

            if saldo <= Decimal('0.00'):
                self.add_error('servicio', f'La Orden #{servicio.servicio_id} no tiene saldo pendiente por liquidar.')
            elif importe and importe > saldo:
                self.add_error(
                    'importe',
                    f'El cobro (${importe:,.2f}) excede el saldo pendiente por liquidar (${saldo:,.2f}).'
                )

        return cleaned


class AjusteInventarioForm(forms.Form):
    TIPOS_AJUSTE = [
        ('AJUSTE_ENTRADA', 'Ajuste de Entrada (+ Suma existencias)'),
        ('AJUSTE_SALIDA', 'Ajuste de Salida (- Descuenta existencias)'),
    ]
    articulo = forms.ModelChoiceField(
        queryset=Articulos.objects.filter(activo=True).order_by('nombre'),
        widget=forms.Select(attrs={'class': 'form-select'})
    )
    tipo = forms.ChoiceField(
        choices=TIPOS_AJUSTE,
        widget=forms.Select(attrs={'class': 'form-select'})
    )
    cantidad = forms.IntegerField(
        min_value=1,
        widget=forms.NumberInput(attrs={'class': 'form-control', 'min': '1', 'value': '1'})
    )
    observaciones = forms.CharField(
        max_length=255,
        widget=forms.TextInput(attrs={'class': 'form-control', 'placeholder': 'Motivo del ajuste físico (merma, conteo cíclico, etc.)'})
    )



REGEX_CORREO_ESTRICTO = re.compile(r'^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$')


class CorreoValidadoMixin:
    """Valida formato estricto con @, dominio con TLD y unicidad en el modelo."""

    def clean_correo(self):
        raw = self.cleaned_data.get('correo')
        if raw is None:
            return None

        correo = raw.strip().lower()
        if not correo:
            return None

        if '@' not in correo:
            raise ValidationError('El correo electrónico debe incluir el símbolo "@".')

        if '..' in correo:
            raise ValidationError('El correo electrónico no puede contener puntos consecutivos.')

        try:
            validate_email(correo)
        except ValidationError:
            raise ValidationError('Ingresa un correo electrónico válido (ejemplo: usuario@dominio.com).')

        if not REGEX_CORREO_ESTRICTO.match(correo):
            raise ValidationError('El dominio del correo debe incluir una extensión válida (ejemplo: .com, .mx).')

        modelo = self._meta.model
        qs = modelo.objects.filter(correo__iexact=correo)
        if self.instance and self.instance.pk:
            qs = qs.exclude(pk=self.instance.pk)
        if qs.exists():
            raise ValidationError('Este correo electrónico ya está registrado en otro registro.')

        return correo


def _widget_correo(placeholder='correo@ejemplo.com'):
    return forms.EmailInput(attrs={
        'class': 'form-control',
        'placeholder': placeholder,
        'pattern': r'^[a-zA-Z0-9._%+\-]+@[a-zA-Z0-9.\-]+\.[a-zA-Z]{2,}$',
        'title': 'Debe incluir @ y un dominio válido (ejemplo: usuario@dominio.com)',
    })


class ClienteForm(CorreoValidadoMixin, forms.ModelForm):
    correo = forms.CharField(required=False, widget=_widget_correo('cliente@ejemplo.com'))

    class Meta:
        model = Clientes
        fields = ['nombre', 'apellido_paterno', 'apellido_materno', 'telefono', 'rfc', 'correo', 'direccion']
        widgets = {
            'nombre': forms.TextInput(attrs={'class': 'form-control'}),
            'apellido_paterno': forms.TextInput(attrs={'class': 'form-control'}),
            'apellido_materno': forms.TextInput(attrs={'class': 'form-control'}),
            'telefono': forms.TextInput(attrs={'class': 'form-control'}),
            'rfc': forms.TextInput(attrs={'class': 'form-control text-uppercase'}),
            'direccion': forms.Textarea(attrs={'class': 'form-control', 'rows': 2}),
        }


class EmpleadoForm(CorreoValidadoMixin, forms.ModelForm):
    correo = forms.CharField(required=False, widget=_widget_correo('empleado@italika.com'))

    class Meta:
        model = Empleados
        fields = ['nombre', 'apellido_paterno', 'apellido_materno', 'puesto', 'nss', 'telefono', 'correo', 'activo']
        widgets = {
            'nombre': forms.TextInput(attrs={'class': 'form-control'}),
            'apellido_paterno': forms.TextInput(attrs={'class': 'form-control'}),
            'apellido_materno': forms.TextInput(attrs={'class': 'form-control'}),
            'puesto': forms.TextInput(attrs={'class': 'form-control'}),
            'nss': forms.TextInput(attrs={'class': 'form-control'}),
            'telefono': forms.TextInput(attrs={'class': 'form-control'}),
            'activo': forms.CheckboxInput(attrs={'class': 'form-check-input'}),
        }


class ProveedorForm(CorreoValidadoMixin, forms.ModelForm):
    correo = forms.CharField(required=False, widget=_widget_correo('ventas@proveedor.com'))

    class Meta:
        model = Proveedores
        fields = ['nombre', 'rfc', 'telefono', 'correo', 'direccion', 'activo']
        widgets = {
            'nombre': forms.TextInput(attrs={'class': 'form-control', 'placeholder': 'Razón social o nombre comercial'}),
            'rfc': forms.TextInput(attrs={'class': 'form-control text-uppercase', 'placeholder': 'XAXX010101000'}),
            'telefono': forms.TextInput(attrs={'class': 'form-control', 'placeholder': '7711234567'}),
            'direccion': forms.Textarea(attrs={'class': 'form-control', 'rows': 2, 'placeholder': 'Dirección fiscal o bodega'}),
            'activo': forms.CheckboxInput(attrs={'class': 'form-check-input'}),
        }


class ArticuloForm(forms.ModelForm):
    UNIDADES = [
        ('PZ', 'Pieza (PZ)'),
        ('L', 'Litro (L)'),
        ('KG', 'Kilogramo (KG)'),
        ('JGO', 'Juego (JGO)'),
    ]
    unidad_medida = forms.ChoiceField(
        choices=UNIDADES,
        widget=forms.Select(attrs={'class': 'form-select'})
    )

    class Meta:
        model = Articulos
        fields = [
            'sku', 'nombre', 'descripcion', 'categoria',
            'unidad_medida', 'precio_venta', 'costo_referencia',
            'stock_minimo', 'activo'
        ]
        widgets = {
            'sku': forms.TextInput(attrs={'class': 'form-control text-uppercase', 'placeholder': 'Ej. ITK-BUJ-001'}),
            'nombre': forms.TextInput(attrs={'class': 'form-control', 'placeholder': 'Nombre de la refacción'}),
            'descripcion': forms.Textarea(attrs={'class': 'form-control', 'rows': 2}),
            'categoria': forms.TextInput(attrs={'class': 'form-control', 'placeholder': 'Ej. Motor, Frenos, Lubricantes'}),
            'precio_venta': forms.NumberInput(attrs={'class': 'form-control', 'step': '0.01', 'min': '0'}),
            'costo_referencia': forms.NumberInput(attrs={'class': 'form-control', 'step': '0.01', 'min': '0'}),
            'stock_minimo': forms.NumberInput(attrs={'class': 'form-control', 'step': '1', 'min': '0'}),
            'activo': forms.CheckboxInput(attrs={'class': 'form-check-input'}),
        }

    def clean_sku(self):
        sku = (self.cleaned_data.get('sku') or '').strip().upper()
        if not sku:
            raise ValidationError('El SKU es obligatorio.')
        qs = Articulos.objects.filter(sku__iexact=sku)
        if self.instance and self.instance.pk:
            qs = qs.exclude(pk=self.instance.pk)
        if qs.exists():
            raise ValidationError(f'El SKU "{sku}" ya existe en el catálogo.')
        return sku