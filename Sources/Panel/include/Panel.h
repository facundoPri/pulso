#pragma once

// -1 consulta, 1 Normal, 2 Fast, 3 Faster. Al escribir, exige el valor anterior.
// Resultados negativos: -1 sin lectura, -2 conflicto, -3 fallo de envío, -4 pantalla incompatible.
int PanelResponse(int requested, int expected, int *before);
int PanelPower(void); // 1 red eléctrica, 0 batería, -1 desconocida
