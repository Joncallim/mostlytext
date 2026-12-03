/*************************************************************************
 * Copyright (c) 2011 AT&T Intellectual Property
 * All rights reserved. This program and the accompanying materials
 * are made available under the terms of the Eclipse Public License v2.0
 * which accompanies this distribution, and is available at
 * https://www.eclipse.org/org/documents/epl-2.0/EPL-2.0.html
 *
 * Contributors: Details at https://graphviz.org
 *************************************************************************/

/*
 * this implements the resistor circuit current model for
 * computing node distance, as an alternative to shortest-path.
 * likely it could be improved by using edge weights, somehow.
 * Return 1 if successful; 0 otherwise (e.g., graph is disconnected).
 */

#include "config.h"

#include <math.h>
#include <stddef.h>

#include	<neatogen/neato.h>

/* Both matrices are scratch storage. Results are valid only on success. */
static int invert_circuit(size_t order, double **conductance, double **inverse)
{
    for (size_t row = 0; row < order; ++row) {
        for (size_t column = 0; column < order; ++column) {
            if (!isfinite(conductance[row][column])) {
                return 0;
            }
            inverse[row][column] = row == column ? 1.0 : 0.0;
        }
    }

    for (size_t column = 0; column < order; ++column) {
        size_t pivot_row = column;
        for (size_t row = column + 1; row < order; ++row) {
            if (fabs(conductance[row][column]) > fabs(conductance[pivot_row][column])) {
                pivot_row = row;
            }
        }
        const double divisor = conductance[pivot_row][column];
        if (divisor == 0.0 || !isfinite(divisor)) {
            return 0;
        }
        double *const basis = conductance[column];
        double *const inverse_basis = inverse[column];
        if (pivot_row != column) {
            for (size_t j = column; j < order; ++j) {
                const double displaced = basis[j];
                basis[j] = conductance[pivot_row][j];
                conductance[pivot_row][j] = displaced;
            }
            for (size_t j = 0; j < order; ++j) {
                const double displaced = inverse_basis[j];
                inverse_basis[j] = inverse[pivot_row][j];
                inverse[pivot_row][j] = displaced;
            }
        }
        basis[column] = 1.0;
        for (size_t j = column + 1; j < order; ++j) {
            basis[j] /= divisor;
            if (!isfinite(basis[j])) {
                return 0;
            }
        }
        for (size_t j = 0; j < order; ++j) {
            inverse_basis[j] /= divisor;
            if (!isfinite(inverse_basis[j])) {
                return 0;
            }
        }

        for (size_t row = 0; row < order; ++row) {
            if (row == column) {
                continue;
            }
            double *const reduced = conductance[row];
            double *const inverse_reduced = inverse[row];
            const double factor = reduced[column];
            if (factor == 0.0) {
                continue;
            }
            reduced[column] = 0.0;
            for (size_t j = column + 1; j < order; ++j) {
                reduced[j] -= factor * basis[j];
                if (!isfinite(reduced[j])) {
                    return 0;
                }
            }
            for (size_t j = 0; j < order; ++j) {
                inverse_reduced[j] -= factor * inverse_basis[j];
                if (!isfinite(inverse_reduced[j])) {
                    return 0;
                }
            }
        }
    }
    return 1;
}

int solveCircuit(int nG, double **Gm, double **Gm_inv)
{
    if (nG <= 0)
        return 0;

    if (Verbose)
	fprintf(stderr, "Calculating circuit model");

    /* set diagonal entries to sum of conductances but ignore nth node */
    for (int i = 0; i < nG; i++) {
	double sum = 0;
	for (int j = 0; j < nG; j++)
	    if (i != j)
		sum += Gm[i][j];
	Gm[i][i] = -sum;
    }
    return invert_circuit((size_t)(nG - 1), Gm, Gm_inv);
}

int circuit_model(graph_t * g, int nG)
{
    double **const Gm = new_array(nG, nG, 0.0);
    double **const Gm_inv = new_array(nG, nG, 0.0);

    int rv = 0;
    /* Use the dense indices assigned by scan_graph_mode for this graph. */
    for (node_t *v = agfstnode(g); v; v = agnxtnode(g, v)) {
        for (edge_t *e = agfstedge(g, v); e; e = agnxtedge(g, e, v)) {
            const int i = ND_id(agtail(e));
            const int j = ND_id(aghead(e));
            if (i < 0 || j < 0 || i >= nG || j >= nG) {
                goto cleanup;
            }
            if (i == j) {
                continue;
            }
            /* conductance is 1/resistance */
            const double resistance = ED_dist(e);
            if (resistance <= 0 || !isfinite(resistance)) {
                goto cleanup;
            }
            const double conductance = -1.0 / resistance;
            if (!isfinite(conductance)) {
                goto cleanup;
            }
            Gm[i][j] = Gm[j][i] = conductance;
        }
    }

    rv = solveCircuit(nG, Gm, Gm_inv);

    if (rv)
	for (int i = 0; i < nG; i++) {
	    for (int j = 0; j < nG; j++) {
		GD_dist(g)[i][j] =
		    Gm_inv[i][i] + Gm_inv[j][j] - 2.0 * Gm_inv[i][j];
	    }
	}
cleanup:
    free_array(Gm);
    free_array(Gm_inv);
    return rv;
}
