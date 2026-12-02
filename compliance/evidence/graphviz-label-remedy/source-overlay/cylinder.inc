/* Approximate each elliptical quadrant by matching its midpoint and endpoint
 * tangents. The circle midpoint gives a tangent factor of 4(sqrt(2)-1)/3. */
static void cylinder_cap(pointf points[7], double rx, double ry, double centre) {
    const pointf axes[] = {{1, 0}, {0, 1}, {-1, 0}};
    const double k = (sqrt(2.0) - 1.0) * (4.0 / 3.0);

    points[0] = (pointf){rx, centre};
    for (size_t segment = 0; segment < 2; ++segment) {
        const pointf a = axes[segment];
        const pointf b = axes[segment + 1];
        points[3 * segment + 1] = (pointf){
            rx * (a.x - k * a.y), centre + ry * (a.y + k * a.x)};
        points[3 * segment + 2] = (pointf){
            rx * (b.x + k * b.y), centre + ry * (b.y - k * b.x)};
        points[3 * segment + 3] = (pointf){rx * b.x, centre + ry * b.y};
    }
}

static pointf cylinder_size(pointf size) {
    size.y *= 1.375;
    return size;
}

static void cylinder_vertices(pointf *vertices, pointf *bounds) {
    const double half_width = bounds->x / 2;
    const double radius = bounds->y / 11;
    const double cap_centre = bounds->y / 2 - radius;

    cylinder_cap(vertices, half_width, radius, cap_centre);
    cylinder_cap(vertices + 9, -half_width, -radius, -cap_centre);

    /* Encode the two straight sides in the cubic path. */
    vertices[7] = vertices[6];
    vertices[8] = vertices[9];
    vertices[16] = vertices[15];
    vertices[17] = vertices[18] = vertices[0];
}

static void cylinder_draw(GVJ_t *job, pointf *outline, size_t count, int filled) {
    pointf rim[7];
    const double centre = outline[0].y;

    for (size_t i = 0; i < sizeof rim / sizeof *rim; ++i) {
        rim[i] = (pointf){outline[i].x, centre - (outline[i].y - centre)};
    }
    gvrender_beziercurve(job, outline, count, filled);
    gvrender_beziercurve(job, rim, sizeof rim / sizeof *rim, 0);
}

