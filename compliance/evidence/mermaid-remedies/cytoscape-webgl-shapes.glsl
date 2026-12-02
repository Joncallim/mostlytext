float circleSD(vec2 point, float radius) {
    return sqrt(dot(point, point)) - radius;
}

float rectangleSD(vec2 point, vec2 halfExtent) {
    vec2 samplePoint = abs(point);
    vec2 nearest = min(samplePoint, halfExtent);
    if (any(notEqual(nearest, samplePoint))) {
        return length(samplePoint - nearest);
    }
    vec2 clearance = halfExtent - samplePoint;
    return -min(clearance.x, clearance.y);
}

float roundRectangleSD(vec2 point, vec2 halfExtent, vec4 radii) {
    int quadrant = (point.x > 0.0 ? 0 : 2) + (point.y > 0.0 ? 0 : 1);
    float radius = radii[quadrant];
    return rectangleSD(point, halfExtent - vec2(radius)) - radius;
}

float ellipseSD(vec2 point, vec2 radii) {
    vec2 samplePoint = abs(point);
    if (radii.y > radii.x) {
        radii = radii.yx;
        samplePoint = samplePoint.yx;
    }
    if (radii.y <= 0.0) {
        return length(samplePoint - vec2(min(samplePoint.x, radii.x), 0.0));
    }
    if (radii.x == radii.y) {
        return circleSD(samplePoint, radii.x);
    }

    // Use the major radius as a scale. Shift the normal parameter by the
    // squared minor radius to avoid subtracting nearly equal values.
    vec2 position = samplePoint / radii.x;
    float minor = radii.y / radii.x;
    float gap = (1.0 - minor) * (1.0 + minor);
    vec2 numerator = vec2(position.x, minor * position.y);
    vec2 nearest;
    if (numerator.y == 0.0) {
        float cosine = min(position.x / gap, 1.0);
        nearest = vec2(cosine, minor * sqrt(max(0.0, 1.0 - cosine * cosine)));
    } else {
        float lower = numerator.y;
        float upper = length(numerator);
        for (int iteration = 0; iteration < 32; ++iteration) {
            // For a point very close to the major axis the root can
            // span many orders of magnitude relative to the upper bound.
            float midpoint = lower < upper * 0.25
                ? sqrt(lower) * sqrt(upper)
                : lower + (upper - lower) * 0.5;
            if (midpoint == lower || midpoint == upper) {
                break;
            }
            vec2 boundary = numerator / vec2(gap + midpoint, midpoint);
            if (dot(boundary, boundary) > 1.0) {
                lower = midpoint;
            } else {
                upper = midpoint;
            }
        }
        vec2 boundary = numerator / vec2(gap + upper, upper);
        nearest = vec2(boundary.x, minor * boundary.y);
    }
    vec2 relative = vec2(position.x, position.y / minor);
    float distanceToBoundary = length(nearest - position) * radii.x;
    return dot(relative, relative) > 1.0 ? distanceToBoundary : -distanceToBoundary;
}
