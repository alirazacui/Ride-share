from math import asin, cos, radians, sin, sqrt

EARTH_RADIUS_KM = 6371.0088


def haversine_km(lat1, lng1, lat2, lng2):
    """Great-circle distance between two points in kilometres."""
    lat1, lng1, lat2, lng2 = map(lambda v: radians(float(v)), (lat1, lng1, lat2, lng2))
    dlat, dlng = lat2 - lat1, lng2 - lng1
    a = sin(dlat / 2) ** 2 + cos(lat1) * cos(lat2) * sin(dlng / 2) ** 2
    return 2 * EARTH_RADIUS_KM * asin(sqrt(a))


def path_length_km(points):
    """Sum of haversine distances over a list of (lat, lng) points."""
    return sum(
        haversine_km(a[0], a[1], b[0], b[1]) for a, b in zip(points, points[1:])
    )


def project_on_path(lat, lng, path):
    """
    Snap a point onto a path (list of (lat, lng)).

    Returns (off_path_km, along_km, (snapped_lat, snapped_lng)):
      off_path_km — how far the point is from the path
      along_km    — distance from the start of the path to the snapped point
    Uses a local flat projection per segment (accurate for city distances).
    """
    lat, lng = float(lat), float(lng)
    km_per_deg_lat = 110.574
    km_per_deg_lng = 111.320 * cos(radians(lat))

    def to_xy(p):
        return ((float(p[1]) - lng) * km_per_deg_lng, (float(p[0]) - lat) * km_per_deg_lat)

    best = None
    travelled = 0.0
    for a, b in zip(path, path[1:]):
        (ax, ay), (bx, by) = to_xy(a), to_xy(b)
        dx, dy = bx - ax, by - ay
        length_sq = dx * dx + dy * dy
        # Closest point on segment a-b to the origin (our point).
        t = 0.0 if length_sq == 0 else max(0.0, min(1.0, -(ax * dx + ay * dy) / length_sq))
        px, py = ax + t * dx, ay + t * dy
        off = sqrt(px * px + py * py)
        segment_km = haversine_km(a[0], a[1], b[0], b[1])
        if best is None or off < best[0]:
            snapped = (float(a[0]) + t * (float(b[0]) - float(a[0])),
                       float(a[1]) + t * (float(b[1]) - float(a[1])))
            best = (off, travelled + t * segment_km, snapped)
        travelled += segment_km
    if best is None:  # a single point
        p = path[0]
        return haversine_km(lat, lng, p[0], p[1]), 0.0, (float(p[0]), float(p[1]))
    return best
