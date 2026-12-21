#ifndef DS005_FAULTS_H
#define DS005_FAULTS_H

#include "array.h"

int inject_fault(DArray *a, const char *name, uint64_t *checksum);

#endif
