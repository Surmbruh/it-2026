from dataclasses import dataclass

FREE_DELIVERY_THRESHOLD = 1500
DELIVERY_FEE = 250


@dataclass(frozen=True)
class Order:
    subtotal: int
    discount: int
    delivery: int

    @property
    def total(self) -> int:
        return self.subtotal - self.discount + self.delivery


def calculate_order(unit_price: int, quantity: int, discount_percent: int = 0) -> Order:
    """Calculate an order in whole rubles, rounding the discount down."""
    if unit_price <= 0 or quantity <= 0 or not 0 <= discount_percent <= 100:
        raise ValueError("Invalid price, quantity, or discount")

    subtotal = unit_price * quantity
    discount = subtotal * discount_percent // 100
    after_discount = subtotal - discount
    delivery = 0 if after_discount >= FREE_DELIVERY_THRESHOLD else DELIVERY_FEE
    return Order(subtotal, discount, delivery)
