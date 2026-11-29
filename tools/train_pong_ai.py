"""Train and INT8-quantize a tiny MLP for the Pong AI paddle.

Architecture: 2 -> 4 -> 1, ReLU hidden, linear output.
The output is the desired signed paddle movement.
"""

import numpy as np

rng = np.random.default_rng(2026)

# Inputs: normalized ball vertical offset and vertical velocity.
y_ball = rng.uniform(-1.0, 1.0, 20000)
vy = rng.uniform(-1.0, 1.0, 20000)
X = np.column_stack((y_ball, vy))

# Target: follow ball position; velocity provides small anticipation.
y = 0.8 * y_ball + 0.2 * vy

def relu(x):
    return np.maximum(x, 0.0)

W1 = rng.normal(0.0, 0.35, (2, 4))
b1 = rng.normal(0.0, 0.1, 4)
W2 = rng.normal(0.0, 0.35, 4)
b2 = np.array(0.0)

lr = 0.02
for _ in range(6000):
    h = relu(X @ W1 + b1)
    pred = h @ W2 + b2
    d_pred = 2.0 * (pred - y) / len(y)

    dW2 = h.T @ d_pred
    db2 = d_pred.sum()
    dh = np.outer(d_pred, W2)
    dz1 = dh * (X @ W1 + b1 > 0.0)
    dW1 = X.T @ dz1
    db1 = dz1.sum(axis=0)

    W1 -= lr * dW1
    b1 -= lr * db1
    W2 -= lr * dW2
    b2 -= lr * db2


def quantize(values, scale_name):
    values = np.asarray(values)
    peak = float(np.max(np.abs(values)))
    if peak == 0:
        return np.zeros(values.shape, dtype=np.int16), 1.0
    q = np.clip(np.rint(values / peak * 127.0), -128, 127).astype(np.int16)
    scale = peak / 127.0
    print(f"{scale_name}: scale={scale:.9f}")
    return q, scale

qW1, sW1 = quantize(W1.flatten(), "W1")
qW1 = qW1.reshape(2, 4)
qb1, sb1 = quantize(b1, "b1")
qW2, sW2 = quantize(W2, "W2")
qb2, sb2 = quantize([float(b2)], "b2")

print("W1 rows (input, hidden):")
print(qW1)
print("b1:", qb1)
print("W2:", qW2)
print("b2:", qb2)

h = relu(X @ W1 + b1)
pred = h @ W2 + b2
print(f"float MSE: {np.mean((pred-y)**2):.6f}")
