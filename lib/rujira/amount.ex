defmodule Rujira.Amount do
  @moduledoc """
  Integer amounts normalized to 8 decimal places.

  All amounts in Rujira are represented as non-negative integers
  where `1.0 = 100_000_000` (1e8). This module provides a single entry point
  `new/1` that accepts any numeric input and normalizes it.

  ## Examples

      iex> Rujira.Amount.new(100)
      {:ok, 100}

      iex> Rujira.Amount.new("500")
      {:ok, 500}

      iex> Rujira.Amount.new("1000.75")
      {:ok, 1000}

      iex> Rujira.Amount.new(Decimal.new("1000"))
      {:ok, 1000}

      iex> Rujira.Amount.new("abc")
      {:error, :invalid_amount}
  """

  @decimals 8
  @precision trunc(:math.pow(10, @decimals))

  @type t :: non_neg_integer()

  @doc "Returns the number of decimal places (8)."
  @spec decimals() :: non_neg_integer()
  def decimals, do: @decimals

  @doc "Returns the precision multiplier (100_000_000)."
  @spec precision() :: non_neg_integer()
  def precision, do: @precision

  @doc """
  Creates an amount from any numeric input.

  Accepts nil, integers, binary strings, Decimals, and floats.
  Decimals and floats are floored to the nearest integer.
  `nil` and `""` pass through as `{:ok, nil}`.

  It never raises, and a wide value is kept exactly: a `Uint128` has up to 39
  digits and a `Uint256` up to 78.

      iex> Rujira.Amount.new("340282366920938463463374607431768211455")
      {:ok, 340282366920938463463374607431768211455}

  A value below zero, one of more than `Rujira.Math.max_digits/0` digits, and
  a `Decimal` that is not a number are `{:error, :invalid_amount}`.

  Returns `{:ok, amount}`, `{:ok, nil}`, or `{:error, :invalid_amount}`.
  """
  @spec new(nil | integer() | String.t() | Decimal.t() | float()) ::
          {:ok, t() | nil} | {:error, :invalid_amount}
  def new(nil), do: {:ok, nil}
  def new(""), do: {:ok, nil}
  def new(value) when is_integer(value) and value >= 0, do: {:ok, value}

  def new(value) when is_binary(value) do
    case Decimal.parse(value, max_digits: Rujira.Math.max_digits()) do
      {decimal, ""} -> new(decimal)
      _ -> {:error, :invalid_amount}
    end
  end

  # Floored with integer arithmetic on the coefficient and the exponent.
  # `Decimal.round/3` works in the `Decimal.Context`, whose 34 digits a
  # `Uint128` (39) and a `Uint256` (78) both exceed: it raised on them.
  def new(%Decimal{coef: coef, exp: exp, sign: sign}) when is_integer(coef) do
    case floor(coef, exp) do
      {:ok, result, _exact?} when sign == 1 -> {:ok, result}
      {:ok, 0, true} -> {:ok, 0}
      _negative_or_too_wide -> {:error, :invalid_amount}
    end
  end

  def new(value) when is_float(value) and value >= 0 do
    value
    |> Decimal.from_float()
    |> new()
  end

  # NaN, an infinity, or anything that is not a number
  def new(_), do: {:error, :invalid_amount}

  # The whole part of `coef * 10^exp`, and whether that was all of it. A
  # negative value with a fraction floors below zero, so only an exact zero
  # is the amount `0`. Nothing wider than `Rujira.Math.max_digits/0` is built:
  # an exponent is refused before it is raised.
  defp floor(0, _exp), do: {:ok, 0, true}

  defp floor(coef, exp) when exp >= 0 do
    if digits(coef) + exp <= Rujira.Math.max_digits(),
      do: {:ok, coef * 10 ** exp, true},
      else: :error
  end

  defp floor(coef, exp) do
    cond do
      digits(coef) + exp > Rujira.Math.max_digits() -> :error
      digits(coef) + exp <= 0 -> {:ok, 0, false}
      true -> {:ok, div(coef, 10 ** -exp), rem(coef, 10 ** -exp) == 0}
    end
  end

  defp digits(coef), do: coef |> Integer.digits() |> length()

  @doc """
  Normalizes an amount from `from_decimals` precision to 8 decimal places.

  ## Examples

      iex> Rujira.Amount.normalize(1_000_000, 6)
      {:ok, 100_000_000}

      iex> Rujira.Amount.normalize(1_000_000_000_000_000_000, 18)
      {:ok, 100_000_000}
  """
  @spec normalize(integer(), non_neg_integer()) :: {:ok, t()} | {:error, :invalid_amount}
  def normalize(amount, from_decimals) when is_integer(amount) and is_integer(from_decimals) do
    result =
      amount
      |> Decimal.new()
      |> Decimal.mult(Decimal.new(10 ** @decimals))
      |> Decimal.div(Decimal.new(10 ** from_decimals))
      |> Decimal.round(0, :floor)
      |> Decimal.to_integer()

    if result >= 0, do: {:ok, result}, else: {:error, :invalid_amount}
  end

  def normalize(_, _), do: {:error, :invalid_amount}

  @doc """
  Converts an 8-decimal integer amount to a `Decimal`.

  ## Examples

      iex> Rujira.Amount.to_decimal(100_000_000)
      Decimal.new("1")

      iex> Rujira.Amount.to_decimal(50_000)
      Decimal.new("0.0005")
  """
  @spec to_decimal(t()) :: Decimal.t()
  def to_decimal(amount) when is_integer(amount) do
    amount
    |> Decimal.new()
    |> Decimal.div(Decimal.new(@precision))
  end

  @doc """
  Formats an 8-decimal integer amount as a human-readable string.

  Trailing zeros are **not** padded — the output width varies with the value.
  Whether that is the intended behaviour for a display helper is under review.

  ## Examples

      iex> Rujira.Amount.format(100_000_000)
      "1"

      iex> Rujira.Amount.format(50_000)
      "0.0005"

      iex> Rujira.Amount.format(123_456_789)
      "1.23456789"
  """
  @spec format(t()) :: String.t()
  def format(amount) when is_integer(amount) do
    amount
    |> to_decimal()
    |> Decimal.to_string(:normal)
  end
end
