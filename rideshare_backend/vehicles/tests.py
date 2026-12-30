from rest_framework.test import APITestCase

from accounts.models import User
from common.testing import client_for, image, make_user, make_vehicle


class VehicleTests(APITestCase):
    def test_requires_driver_details(self):
        user = make_user('p@example.com')
        res = client_for(user).get('/api/v1/vehicles/')
        self.assertEqual(res.status_code, 403)
        self.assertEqual(res.data['code'], 'driver_details_required')

    def test_add_vehicle_rules(self):
        driver = make_user('d@example.com', driver=True)
        client = client_for(driver)
        data = {'company': 'Honda', 'model_name': 'CD 70', 'plate_number': 'lez-123',
                'vehicle_type': 'TW', 'color': 'Red', 'seats': 5, 'fuel_type': 'PETROL',
                'front_image': image(), 'registration_image': image()}
        res = client.post('/api/v1/vehicles/', data, format='multipart')
        self.assertEqual(res.status_code, 201, res.data)
        self.assertEqual(res.data['seats'], 2)          # bikes are always 2
        self.assertEqual(res.data['plate_number'], 'LEZ-123')
        self.assertEqual(res.data['status'], 'PENDING')

        # Duplicate plate
        res = client.post('/api/v1/vehicles/', {**data, 'front_image': image(),
                                                'registration_image': image()},
                          format='multipart')
        self.assertIn('plate_number', res.data)

        # Other users cannot see it
        other = make_user('o@example.com', driver=True)
        self.assertEqual(client_for(other).get('/api/v1/vehicles/').data['count'], 0)

    def test_deleted_vehicle_can_be_added_again(self):
        owner = make_user('again@example.com', driver=True)
        old = make_vehicle(owner)
        old.is_active = False
        old.save()
        new = make_vehicle(owner)  # same plate number
        self.assertEqual(new.plate_number, old.plate_number)
