defmodule Rujira.Thorchain.Address do
  @moduledoc """
  Helpers for deriving THORChain addresses.

  An account address is the bech32 form of 20 bytes. For a module account
  those are the first 20 bytes of `sha256(name)`; for a key account they are
  `ripemd160(sha256(public_key))` of its compressed secp256k1 public key.

  The 20 bytes are encoded without padding: 160 bits are exactly 32 five-bit
  groups. `Bech32.encode/2` (bech32 1.0) pads its input, which turns the same
  20 bytes into 33 groups - a string that looks like an address and carries a
  valid checksum, but names a different account. Derive addresses through this
  module rather than through `Bech32.encode/2`.
  """

  @doc "Derives a THORChain module account address from a module name."
  @spec module_address(binary()) :: String.t()
  def module_address(name) do
    name
    |> then(&:crypto.hash(:sha256, &1))
    |> binary_part(0, 20)
    |> encode("thor")
  end

  @doc """
  The account address of a compressed secp256k1 public key:
  `bech32(prefix, ripemd160(sha256(public_key)))`.

  `public_key` is the 33 raw bytes - a `0x02` or `0x03` tag and the x
  coordinate - as a `cosmos.crypto.secp256k1.PubKey` carries them. Anything
  else, an uncompressed key included, is `{:error, :invalid_public_key}`. The
  key is not checked to be a point on the curve.

      iex> key = Base.decode16!("02D22AB3A892E550E041E25DA0537967355BCFB8EA9700FC49DDC05ADE647FE391")
      iex> Rujira.Thorchain.Address.from_public_key(key)
      {:ok, "thor1jrp7d88zhlqhagf8vhar480ef0xps6tc7p884d"}
  """
  @spec from_public_key(binary(), String.t()) ::
          {:ok, String.t()} | {:error, :invalid_public_key | :invalid_prefix}
  def from_public_key(public_key, prefix \\ "thor")

  def from_public_key(<<tag, _x::binary-32>> = public_key, prefix) when tag in [2, 3] do
    :ripemd160
    |> :crypto.hash(:crypto.hash(:sha256, public_key))
    |> from_hash(prefix)
  end

  def from_public_key(_public_key, _prefix), do: {:error, :invalid_public_key}

  @doc """
  The account address of 20 account bytes - the hash `from_public_key/2`
  derives, or the bytes of an address under another prefix.

  Anything but 20 bytes is `{:error, :invalid_hash}`, and a prefix that is
  not a non-empty lowercase string is `{:error, :invalid_prefix}`.

      iex> Rujira.Thorchain.Address.from_hash(<<0::160>>, "sthor")
      {:ok, "sthor1qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqpa9jyu"}
  """
  @spec from_hash(binary(), String.t()) ::
          {:ok, String.t()} | {:error, :invalid_hash | :invalid_prefix}
  def from_hash(hash, prefix \\ "thor")

  def from_hash(<<_::binary-20>> = hash, prefix) when is_binary(prefix) do
    if prefix =~ ~r/\A[a-z0-9]+\z/,
      do: {:ok, encode(hash, prefix)},
      else: {:error, :invalid_prefix}
  end

  def from_hash(<<_::binary-20>>, _prefix), do: {:error, :invalid_prefix}
  def from_hash(_hash, _prefix), do: {:error, :invalid_hash}

  # Unpadded: 160 bits are exactly 32 five-bit groups.
  defp encode(<<_::binary-20>> = bytes, prefix) do
    Bech32.encode_from_5bit(prefix, Bech32.convertbits(bytes, 8, 5, false))
  end
end
