* DRECT1A is a teaching model for a 1 A silicon rectifier, not a vendor model.
* The parameters are chosen for transparent DC trends, not extracted from
* the Diodes Incorporated 1N4001-1N4007 datasheet or from a measured unit.
.model DRECT1A D(Is=1e-9 N=1.7 Rs=0.05 Cjo=50p Vj=0.7 M=0.333
+ tt=0 BV=75 IBV=1u XTI=3 EG=1.11)
