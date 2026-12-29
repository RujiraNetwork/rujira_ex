defmodule Rujira.CosmWasm.FixedPoint do
  @moduledoc false
  # The arithmetic behind `Rujira.CosmWasm.Decimal` and
  # `Rujira.CosmWasm.Decimal256`, which differ only in their bound. Every
  # function takes the bound as `max`; the two modules pass their own.
  #
  # A value is its atomics: a non-negative integer with 18 implied fractional
  # digits. Elixir integers are unbounded, so an intermediate never wraps: the
  # full product or quotient is computed and then checked against the bound,
  # which is what CosmWasm does in a type twice as wide.

  import Bitwise

  @places 18
  @one 10 ** @places

  defguardp is_value(a, max) when is_integer(a) and a >= 0 and a <= max

  @spec one() :: pos_integer()
  def one, do: @one

  @spec places() :: pos_integer()
  def places, do: @places

  # --- Construction ---

  @spec from_atomics(term(), pos_integer()) ::
          {:ok, non_neg_integer()} | {:error, :overflow | :invalid_decimal}
  def from_atomics(a, max) when is_value(a, max), do: {:ok, a}
  def from_atomics(a, _max) when is_integer(a) and a > 0, do: {:error, :overflow}
  def from_atomics(_a, _max), do: {:error, :invalid_decimal}

  # `Decimal::from_str`: a whole part, and after one `.` at most 18 fractional
  # digits. Digits only - see the moduledocs for the `+` CosmWasm lets through.
  @spec from_string(term(), pos_integer()) ::
          {:ok, non_neg_integer()} | {:error, :overflow | :invalid_decimal}
  def from_string(string, max) when is_binary(string) do
    case Regex.run(~r/\A([0-9]+)(?:\.([0-9]{1,18}))?\z/, string, capture: :all_but_first) do
      [whole] -> parts(whole, "", max)
      [whole, fraction] -> parts(whole, fraction, max)
      nil -> {:error, :invalid_decimal}
    end
  end

  def from_string(_string, _max), do: {:error, :invalid_decimal}

  # The length is checked before the digits become an integer, so a long
  # string costs nothing: no bound here has more than 78 digits.
  defp parts(whole, fraction, max) do
    if byte_size(String.trim_leading(whole, "0")) > 78 do
      {:error, :overflow}
    else
      fraction = String.pad_trailing(fraction, @places, "0")
      from_atomics(String.to_integer(whole) * @one + String.to_integer(fraction), max)
    end
  end

  # A `Decimal` struct, when it is exactly a value of this type: finite, not
  # below zero, and with nothing beyond the 18th fractional digit.
  @spec from_decimal(term(), pos_integer()) ::
          {:ok, non_neg_integer()} | {:error, :overflow | :invalid_decimal}
  def from_decimal(%Decimal{coef: 0}, _max), do: {:ok, 0}

  def from_decimal(%Decimal{sign: 1, coef: coef, exp: exp}, max) when is_integer(coef) do
    shift = exp + @places

    cond do
      # wider than any bound, before the power is raised
      shift > 78 -> {:error, :overflow}
      shift >= 0 -> from_atomics(coef * 10 ** shift, max)
      -shift > 96 -> {:error, :invalid_decimal}
      rem(coef, 10 ** -shift) == 0 -> from_atomics(div(coef, 10 ** -shift), max)
      true -> {:error, :invalid_decimal}
    end
  end

  def from_decimal(_decimal, _max), do: {:error, :invalid_decimal}

  # --- Conversion ---

  # CosmWasm's `Display`: the whole part, and the fraction without its
  # trailing zeros.
  @spec to_string(non_neg_integer()) :: String.t()
  def to_string(a) do
    whole = Integer.to_string(div(a, @one))

    case rem(a, @one) do
      0 ->
        whole

      fraction ->
        fraction =
          fraction
          |> Integer.to_string()
          |> String.pad_leading(@places, "0")
          |> String.trim_trailing("0")

        whole <> "." <> fraction
    end
  end

  # Built from the coefficient and the exponent: parsing the printed string
  # is refused by `Decimal` beyond its digit limit, which a `Decimal256` and
  # even a large `Decimal` exceed.
  @spec to_decimal(non_neg_integer()) :: Decimal.t()
  def to_decimal(a), do: stripped(a, -@places)

  defp stripped(coef, exp) when exp < 0 and coef != 0 and rem(coef, 10) == 0,
    do: stripped(div(coef, 10), exp + 1)

  defp stripped(0, _exp), do: Decimal.new(1, 0, 0)
  defp stripped(coef, exp), do: Decimal.new(1, coef, exp)

  # --- Arithmetic ---

  @type result :: {:ok, non_neg_integer()} | {:error, atom()}

  # `checked_mul`: floor(a * b / 10^18).
  @spec mul(term(), term(), pos_integer()) :: result()
  def mul(a, b, max) when is_value(a, max) and is_value(b, max),
    do: bound(div(a * b, @one), max)

  def mul(_a, _b, _max), do: {:error, :invalid_decimal}

  # `checked_div` and `checked_from_ratio`: floor(a * 10^18 / b). Zero is
  # looked at before the bound, as CosmWasm does.
  @spec ratio(term(), term(), pos_integer()) :: result()
  def ratio(a, 0, max) when is_value(a, max), do: {:error, :divide_by_zero}

  def ratio(a, b, max) when is_value(a, max) and is_value(b, max),
    do: bound(div(a * @one, b), max)

  def ratio(_a, _b, _max), do: {:error, :invalid_decimal}

  @spec add(term(), term(), pos_integer()) :: result()
  def add(a, b, max) when is_value(a, max) and is_value(b, max), do: bound(a + b, max)
  def add(_a, _b, _max), do: {:error, :invalid_decimal}

  @spec sub(term(), term(), pos_integer()) :: result()
  def sub(a, b, max) when is_value(a, max) and is_value(b, max), do: bound(a - b, max)
  def sub(_a, _b, _max), do: {:error, :invalid_decimal}

  # `checked_ceil`: the next whole number, which can lie above the bound.
  @spec ceil(term(), pos_integer()) :: result()
  def ceil(a, max) when is_value(a, max), do: bound(div(a + @one - 1, @one) * @one, max)
  def ceil(_a, _max), do: {:error, :invalid_decimal}

  # `sqrt`: the highest precision p <= 9 for which a * 100^p stays within the
  # bound, then isqrt(a * 100^p) * 10^(9 - p). The root of at most `max` needs
  # no check of its own.
  @spec sqrt(non_neg_integer(), pos_integer()) :: non_neg_integer()
  def sqrt(a, max) do
    Enum.find_value(9..0//-1, fn precision ->
      inner = a * 100 ** precision
      if inner <= max, do: isqrt(inner) * 10 ** (9 - precision)
    end)
  end

  # The integer square root, floored. Newton from above: the first guess is
  # a power of two at or over the root, and the steps only decrease.
  @spec isqrt(non_neg_integer()) :: non_neg_integer()
  def isqrt(0), do: 0
  def isqrt(n) when is_integer(n) and n > 0, do: newton(n, 1 <<< div(bit_length(n) + 1, 2))

  defp newton(n, x) do
    y = div(x + div(n, x), 2)
    if y >= x, do: x, else: newton(n, y)
  end

  # The bits of `n > 0`, from its bytes: the whole bytes below the first, and
  # the first byte's own bits.
  defp bit_length(n) do
    <<first, rest::binary>> = :binary.encode_unsigned(n)
    byte_size(rest) * 8 + length(Integer.digits(first, 2))
  end

  defp bound(a, _max) when a < 0, do: {:error, :underflow}
  defp bound(a, max) when a <= max, do: {:ok, a}
  defp bound(_a, _max), do: {:error, :overflow}
end
