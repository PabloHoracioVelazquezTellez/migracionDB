from django import template

register = template.Library()


@register.filter
def moneda(valor):
    try:
        return f"${float(valor):,.2f}"
    except (ValueError, TypeError):
        return "$0.00"


@register.filter
def badge_estado(estado):
    mapa = {
        'BORRADOR': 'bg-warning text-dark',
        'CONFIRMADA': 'bg-success',
        'RECIBIDA': 'bg-success',
        'RECIBIDO': 'bg-secondary',
        'DIAGNOSTICO': 'bg-info text-dark',
        'EN_REPARACION': 'bg-primary',
        'TERMINADO': 'bg-success',
        'ENTREGADO': 'bg-dark',
        'CANCELADA': 'bg-danger',
        'CANCELADO': 'bg-danger',
    }
    return mapa.get(estado, 'bg-secondary')