import unittest

from app import Order, calculate_order


class CheckoutTests(unittest.TestCase):
    def test_paid_delivery(self):
        order = calculate_order(1000, 1, 10)
        self.assertEqual(order, Order(1000, 100, 250))
        self.assertEqual(order.total, 1150)

    def test_above_threshold(self):
        self.assertEqual(calculate_order(850, 2, 10).total, 1530)

    def test_exact_threshold(self):
        self.assertEqual(calculate_order(750, 2).total, 1500)

    def test_discount_can_remove_free_delivery(self):
        self.assertEqual(calculate_order(750, 2, 10).total, 1600)

    def test_rounding(self):
        self.assertEqual(calculate_order(333, 1, 10).discount, 33)

    def test_invalid_input(self):
        for args in [(0, 1, 0), (500, 0, 0), (500, 1, 101), (500, 1, -1)]:
            with self.subTest(args=args), self.assertRaises(ValueError):
                calculate_order(*args)
