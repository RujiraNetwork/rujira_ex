defmodule Rujira.Thorchain.AddressTest do
  use ExUnit.Case, async: true

  alias Rujira.Thorchain
  alias Rujira.Thorchain.Address

  doctest Rujira.Thorchain.Address

  # Signers of mainnet transactions (thorchain-1): the public key is the one in
  # the transaction's `SignerInfo`, the address its message's `sender`.
  @mainnet [
    # height 27,952,981, tx 7A93C704F22E3569DBFF2D6191338F4FC160611DDEE529609712FAC53543FDB6
    {"02d22ab3a892e550e041e25da0537967355bcfb8ea9700fc49ddc05ade647fe391",
     "thor1jrp7d88zhlqhagf8vhar480ef0xps6tc7p884d"},
    # height 27,952,981, tx C1FEDFF1F1082684ACE2698B4C7D7FD5FAB38FCBE29023FB45425A47546BC54C
    {"0254c3fb48686ef5a868d76ca58af887ab08e1d0e1ab5b778ecf53a1f53ab94d2a",
     "thor1luh77nn37wtsdj2jff7jwcegdukjz7mg8zdhd6"},
    # height 27,952,977, tx 37FC1081D2847D222BC73CD210131F5DF616E74520C1BA21BCC10D3AA94F7B86
    {"02a3d0728674c58aebfca3739bf3c1eb205cd3659c866163961556b86edb2a004e",
     "thor1kr08pw3rtng29tj63jgwx22vp4e447mhrcvxyd"}
  ]

  defp key(hex), do: Base.decode16!(hex, case: :lower)

  describe "from_public_key/2" do
    test "gives the address of a mainnet signer" do
      for {hex, address} <- @mainnet do
        assert Address.from_public_key(key(hex)) == {:ok, address}
      end
    end

    test "defaults to the thor prefix and takes another" do
      [{hex, address} | _] = @mainnet

      assert Address.from_public_key(key(hex), "thor") == {:ok, address}
      assert {:ok, "sthor1" <> _ = stagenet} = Address.from_public_key(key(hex), "sthor")

      # the same 20 bytes under either prefix
      assert {:ok, "thor", bytes} = Bech32.decode(address)
      assert {:ok, "sthor", ^bytes} = Bech32.decode(stagenet)
    end

    test "the address decodes to ripemd160(sha256(key))" do
      for {hex, address} <- @mainnet do
        hash = :crypto.hash(:ripemd160, :crypto.hash(:sha256, key(hex)))
        assert {:ok, "thor", ^hash} = Bech32.decode(address)
      end
    end

    test "is not what the padding Bech32.encode/2 gives" do
      [{hex, address} | _] = @mainnet
      hash = :crypto.hash(:ripemd160, :crypto.hash(:sha256, key(hex)))

      padded = Bech32.encode("thor", hash)

      assert String.length(address) == 43
      assert String.length(padded) == 44
      refute padded == address
    end

    test "rejects anything but a 33-byte compressed key" do
      [{hex, _} | _] = @mainnet
      <<_tag, x::binary-32>> = key(hex)

      assert Address.from_public_key(<<4, x::binary, x::binary>>) == {:error, :invalid_public_key}
      assert Address.from_public_key(<<4, x::binary>>) == {:error, :invalid_public_key}
      assert Address.from_public_key(x) == {:error, :invalid_public_key}
      assert Address.from_public_key(hex) == {:error, :invalid_public_key}
      assert Address.from_public_key("") == {:error, :invalid_public_key}
      assert Address.from_public_key(nil) == {:error, :invalid_public_key}
    end

    test "rejects a prefix bech32 cannot carry" do
      [{hex, _} | _] = @mainnet

      assert Address.from_public_key(key(hex), "") == {:error, :invalid_prefix}
      assert Address.from_public_key(key(hex), "THOR") == {:error, :invalid_prefix}
      assert Address.from_public_key(key(hex), :thor) == {:error, :invalid_prefix}
    end
  end

  describe "from_hash/2" do
    test "encodes 20 bytes, and round-trips through Bech32.decode/1" do
      hash = :crypto.hash(:ripemd160, "anything")

      assert {:ok, address} = Address.from_hash(hash)
      assert {:ok, "thor", ^hash} = Bech32.decode(address)
    end

    test "agrees with module_address/1 on a module account's bytes" do
      hash = binary_part(:crypto.hash(:sha256, "thorchain"), 0, 20)

      assert Address.from_hash(hash) == {:ok, Address.module_address("thorchain")}
    end

    test "rejects anything but 20 bytes" do
      assert Address.from_hash(<<0::152>>) == {:error, :invalid_hash}
      assert Address.from_hash(<<0::256>>) == {:error, :invalid_hash}
      assert Address.from_hash(nil) == {:error, :invalid_hash}
    end

    test "rejects a prefix bech32 cannot carry" do
      assert Address.from_hash(<<0::160>>, "") == {:error, :invalid_prefix}
      assert Address.from_hash(<<0::160>>, "Thor") == {:error, :invalid_prefix}
      assert Address.from_hash(<<0::160>>, "thor\n") == {:error, :invalid_prefix}
      assert Address.from_hash(<<0::160>>, nil) == {:error, :invalid_prefix}
    end
  end

  describe "module_address/1" do
    test "is unchanged" do
      assert Address.module_address("thorchain") == "thor1v8ppstuf6e3x0r4glqc68d5jqcs2tf38cg2q6y"
    end
  end

  describe "the Rujira.Thorchain facade" do
    test "delegates both" do
      [{hex, address} | _] = @mainnet
      assert {:ok, "thor", hash} = Bech32.decode(address)

      assert Thorchain.address_from_public_key(key(hex)) == {:ok, address}
      assert Thorchain.address_from_hash(hash) == {:ok, address}
    end
  end
end
