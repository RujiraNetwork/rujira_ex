// Vectors of CosmWasm's fixed-point arithmetic, from cosmwasm-std itself.
// Deterministic: a fixed-seed xorshift, no clock, no OS randomness.
use cosmwasm_std::{
    CheckedFromRatioError, Decimal, Decimal256, Uint128, Uint256,
};
use serde_json::{json, Value};
use std::str::FromStr;

struct Rng(u64);
impl Rng {
    fn next(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.0 = x;
        x
    }
    fn bytes<const N: usize>(&mut self) -> [u8; N] {
        let mut out = [0u8; N];
        for chunk in out.chunks_mut(8) {
            let v = self.next().to_be_bytes();
            chunk.copy_from_slice(&v[..chunk.len()]);
        }
        out
    }
}

fn ratio_err(e: CheckedFromRatioError) -> Value {
    match e {
        CheckedFromRatioError::DivideByZero => json!("divide_by_zero"),
        CheckedFromRatioError::Overflow => json!("overflow"),
    }
}

macro_rules! vectors {
    ($name:ident, $dec:ty, $uint:ty, $bytes:expr, $bits:expr) => {
        fn $name(rng: &mut Rng) -> Value {
            let one = <$dec>::one().atomics();
            let max = <$uint>::MAX;
            let u = |n: u128| <$uint>::from(n);
            let mut values: Vec<$uint> = vec![
                u(0), u(1), u(2), u(3), u(999_999_999_999_999_999), one, one + u(1),
                one + one, one * u(3), u(500_000_000_000_000_000), u(1u128 << 64),
                u(u64::MAX as u128), u(10u128.pow(27)), u(10u128.pow(36)), u(u128::MAX / 3),
                max, max - u(1), max / u(2), max / u(2) + u(1), max / one, max / one + u(1),
                max - one, max - one + u(1), (max / one) * one,
            ];
            // random values of every width, so products land on both sides of the bound
            for i in 0..160u32 {
                let raw = <$uint>::from_be_bytes(rng.bytes::<$bytes>());
                let shift = (rng.next() % $bits) as u32;
                let v = raw >> shift;
                values.push(if i % 7 == 0 { v / one * one } else { v });
            }

            let a = |v: &$uint| v.to_string();
            let d = |v: $uint| <$dec>::new(v);
            let ok = |v: $dec| json!(v.atomics().to_string());

            let mut binary: Vec<Value> = vec![];
            let n = values.len();
            let mut pairs: Vec<(usize, usize)> = vec![];
            for i in 0..24 { for j in 0..24 { if (i + j) % 3 == 0 || i == j || j < 4 { pairs.push((i, j)); } } }
            for _ in 0..150 {
                pairs.push(((rng.next() as usize) % n, (rng.next() as usize) % n));
            }
            for (i, j) in pairs {
                let (x, y) = (values[i], values[j]);
                binary.push(json!([
                    a(&x), a(&y),
                    d(x).checked_mul(d(y)).map(ok).unwrap_or(json!("overflow")),
                    d(x).checked_div(d(y)).map(ok).unwrap_or_else(ratio_err),
                    d(x).checked_add(d(y)).map(ok).unwrap_or(json!("overflow")),
                    d(x).checked_sub(d(y)).map(ok).unwrap_or(json!("underflow")),
                    <$dec>::checked_from_ratio(x, y).map(ok).unwrap_or_else(ratio_err),
                ]));
            }

            let unary: Vec<Value> = values.iter().map(|v| {
                let x = d(*v);
                json!([
                    a(v), x.to_string(), ok(x.sqrt()), ok(x.floor()),
                    x.checked_ceil().map(ok).unwrap_or(json!("overflow")),
                    x.to_uint_floor().to_string(), x.to_uint_ceil().to_string(),
                ])
            }).collect();

            let whole_max = (max / one).to_string();
            let whole_over = (max / one + u(1)).to_string();
            let mut strings: Vec<String> = [
                "0", "1", "1.0", "1.5", "0.5", "00", "01", "001.500", "1.000000000000000000",
                "0.000000000000000001", "0.0000000000000000001", "1.0000000000000000000",
                "", ".", ".5", "1.", "+1", "-1", "+1.5", "1.+5", "1.-5", " 1", "1 ", "1e3", "1E3",
                "0x10", "1_000", "1,5", "1.5.5", "abc", "1.a", "NaN", "inf", "١",
                "0.999999999999999999", "123456789.123456789", "1.+0", "+0", "-0", "0.0",
            ].iter().map(|s| s.to_string()).collect();
            strings.push(<$dec>::MAX.to_string());
            strings.push(whole_max.clone());
            strings.push(whole_over.clone());
            strings.push(format!("{}.999999999999999999", whole_max));
            strings.push(format!("{}0", <$dec>::MAX.to_string()));
            let from_str: Vec<Value> = strings.iter().map(|s| {
                json!([s, <$dec>::from_str(s).ok().map(|v| v.atomics().to_string())])
            }).collect();

            json!({ "max": max.to_string(), "binary": binary, "unary": unary, "from_str": from_str })
        }
    };
}

vectors!(decimal, Decimal, Uint128, 16, 128);
vectors!(decimal256, Decimal256, Uint256, 32, 256);

fn main() {
    let mut rng = Rng(0x9E37_79B9_7F4A_7C15);
    let out = json!({
        "generator": "cosmwasm-std 2.2.2, Rust 1.82.0: Decimal and Decimal256, checked operations; fixed-seed xorshift",
        "format": {
            "binary": ["a", "b", "mul", "div", "add", "sub", "from_ratio"],
            "unary": ["a", "string", "sqrt", "floor", "ceil", "to_uint_floor", "to_uint_ceil"],
            "from_str": ["string", "atomics"],
            "note": "a and b are atomics. A result is atomics, or overflow, underflow or divide_by_zero where the checked operation errs. from_str's atomics is null where CosmWasm refuses the string."
        },
        "decimal": decimal(&mut rng),
        "decimal256": decimal256(&mut rng),
    });
    // one row a line
    println!("{}", serde_json::to_string(&out).unwrap().replace("],[", "],\n["));
}
