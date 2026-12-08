defmodule Rujira.Thorchain.MemoTest do
  use ExUnit.Case, async: true

  alias Rujira.Thorchain.Memo

  @thor "thor1qd4my7934h2sn5ag5eaqsde39va4ex2asz3yv5"
  @evm "0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed"
  @btc "bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh"
  @tron "TKhhunRaqvdTWCDPZUQzyBBoDgFnDRtRuJ"

  describe "parse/1 secured deposit" do
    test "secure+ returns a deposit to the address" do
      assert Memo.parse("secure+:#{@thor}") == {:ok, {:secured_deposit, @thor}}
    end

    test "prefix matches in upper and mixed case" do
      assert Memo.parse("SECURE+:#{@thor}") == {:ok, {:secured_deposit, @thor}}
      assert Memo.parse("Secure+:#{@thor}") == {:ok, {:secured_deposit, @thor}}
    end
  end

  describe "parse/1 secured withdraw" do
    test "secure- returns a withdrawal to the address" do
      assert Memo.parse("secure-:#{@btc}") == {:ok, {:secured_withdraw, @btc}}
    end

    test "prefix matches in upper and mixed case" do
      assert Memo.parse("SECURE-:#{@btc}") == {:ok, {:secured_withdraw, @btc}}
      assert Memo.parse("sEcUrE-:#{@btc}") == {:ok, {:secured_withdraw, @btc}}
    end

    test "keeps the address casing (EVM checksum, base58)" do
      assert Memo.parse("secure-:#{@evm}") == {:ok, {:secured_withdraw, @evm}}
      assert Memo.parse("SECURE-:#{@tron}") == {:ok, {:secured_withdraw, @tron}}
    end

    test "keeps a bech32 address's casing, upper or lower" do
      upper = String.upcase(@btc)

      assert Memo.parse("secure-:#{upper}") == {:ok, {:secured_withdraw, upper}}

      assert Memo.parse("SECURE+:#{String.upcase(@thor)}") ==
               {:ok, {:secured_deposit, String.upcase(@thor)}}
    end
  end

  describe "parse/1 trailing fields" do
    test "fields after the address are ignored" do
      assert Memo.parse("secure+:#{@thor}:extra:fields") == {:ok, {:secured_deposit, @thor}}
      assert Memo.parse("secure-:#{@evm}:") == {:ok, {:secured_withdraw, @evm}}
    end

    test "anything after a pipe is dropped before splitting, as THORNode does" do
      assert Memo.parse("secure+:#{@thor}|ref") == {:ok, {:secured_deposit, @thor}}
      assert Memo.parse("secure-:#{@evm}|a:b") == {:ok, {:secured_withdraw, @evm}}
      assert Memo.parse("secure+|#{@thor}") == {:error, :invalid_memo}
      assert Memo.parse("secure+:|#{@thor}") == {:error, :invalid_memo}
    end
  end

  describe "parse/1 invalid secured memo" do
    test "an empty address is invalid" do
      assert Memo.parse("secure+:") == {:error, :invalid_memo}
      assert Memo.parse("SECURE-:") == {:error, :invalid_memo}
      assert Memo.parse("secure-::#{@evm}") == {:error, :invalid_memo}
    end

    test "a missing address is invalid" do
      assert Memo.parse("secure+") == {:error, :invalid_memo}
      assert Memo.parse("Secure-") == {:error, :invalid_memo}
    end
  end

  describe "parse/1 unsupported memo" do
    test "nil and empty memos are unsupported" do
      assert Memo.parse(nil) == {:error, :unsupported}
      assert Memo.parse("") == {:error, :unsupported}
    end

    test "swap, outbound and refund memos are unsupported" do
      assert Memo.parse("=:TRON~USDT-TR7NHQJEKQXGTCI8Q8ZY4PL8OTSZGJLJ6T:#{@thor}:0/1/0") ==
               {:error, :unsupported}

      assert Memo.parse("OUT:090BB6A6E1B7C3A6F0D1E2F3A4B5C6D7E8F90A1B2C3D4E5F60718293A4B56F25") ==
               {:error, :unsupported}

      assert Memo.parse("REFUND:00000000D31F") == {:error, :unsupported}
    end

    test "a memo that only starts like a secured prefix is unsupported" do
      assert Memo.parse("secure:#{@thor}") == {:error, :unsupported}
      assert Memo.parse("secure++:#{@thor}") == {:error, :unsupported}
    end
  end
end
