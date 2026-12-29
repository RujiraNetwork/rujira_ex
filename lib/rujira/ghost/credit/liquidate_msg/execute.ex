defmodule Rujira.Ghost.Credit.LiquidateMsg.Execute do
  @moduledoc """
  A liquidation step that executes a message on another contract
  (`LiquidateMsg::Execute`), typically the swap that turns collateral into the
  debt asset.

  `msg` is the contract payload base64-decoded - the raw bytes, not parsed JSON.

  One shape since credit v1.0.0; unknown extra keys are ignored:

  | Shape | Upstream                            | Keys                         |
  | ----- | ----------------------------------- | ---------------------------- |
  | E1    | credit v1.0.0 (`355aafa`) and later | `contract_addr, msg, funds`  |
  """

  alias Rujira.Amount
  alias Rujira.Assets
  alias Rujira.Assets.Asset
  alias Rujira.Coin
  alias Rujira.Node
  alias Rujira.String

  # --- Struct ---

  defstruct contract: nil, msg: nil, funds: []

  @type t :: %__MODULE__{
          contract: String.t() | nil,
          msg: binary() | nil,
          funds: [Coin.t()]
        }

  # --- Construction ---

  @doc """
  Builds the step from the variant's wire form.

  Each of `funds` is named with `Rujira.Assets.from_denom/2`, which reads a
  token-factory (`x/…`) denom's metadata from the node. `opts` is passed to it,
  so `metadata: false` decodes the step without a read.
  """
  @spec new(map(), Node.opts()) :: {:ok, t()} | {:error, term()}
  def new(attrs, opts \\ [])

  def new(%{"contract_addr" => contract, "msg" => msg, "funds" => funds}, opts)
      when is_binary(contract) and is_list(funds) do
    with {:ok, msg} <- decode_msg(msg),
         {:ok, funds} <- Rujira.Enum.reduce_while_ok(funds, [], &coin(&1, opts)) do
      {:ok, %__MODULE__{contract: contract, msg: msg, funds: funds}}
    end
  end

  def new(_, _), do: {:error, :invalid_attrs}

  @doc """
  Builds the step from the message to execute, as a term: it is encoded to
  JSON here, where `new/2` takes it already encoded and base64-wrapped.

      iex> swap = %{"swap" => %{"min_return" => "990"}}
      iex> {:ok, step} = Rujira.Ghost.Credit.LiquidateMsg.Execute.from_term("thor1fin", swap)
      iex> step.msg
      ~s({"swap":{"min_return":"990"}})

  `funds` is what the account sends along from its own balance, as
  `Rujira.Coin`s. A term `JSON` cannot encode is `{:error, :invalid_msg}`.

  A map is encoded with its keys in Elixir's map order, which a CosmWasm
  contract does not depend on. To send exact bytes, set `msg` on the struct.
  """
  @spec from_term(String.t(), term(), [Coin.t()]) :: {:ok, t()} | {:error, term()}
  def from_term(contract, term, funds \\ [])

  def from_term(contract, term, funds) when is_binary(contract) and is_list(funds) do
    with :ok <- coins(funds),
         {:ok, msg} <- encode_term(term) do
      {:ok, %__MODULE__{contract: contract, msg: msg, funds: funds}}
    end
  end

  def from_term(_, _, _), do: {:error, :invalid_attrs}

  # --- Wire ---

  @doc """
  The step as the contract takes it, the inverse of `new/2`:

      %{"execute" => %{"contract_addr" => contract, "msg" => base64, "funds" => [%{"denom" => denom, "amount" => "1000"}]}}

  `msg` is base64 of the struct's bytes and each amount an integer string. A
  fund whose asset has no bank denom is `{:error, :no_native_denom}`; a step
  with no contract or no message is `{:error, :invalid_attrs}`.
  """
  @spec to_msg(t()) :: {:ok, map()} | {:error, term()}
  def to_msg(%__MODULE__{contract: contract, msg: msg, funds: funds})
      when is_binary(contract) and is_binary(msg) and is_list(funds) do
    with {:ok, funds} <- Rujira.Enum.reduce_while_ok(funds, [], &fund/1) do
      {:ok,
       %{
         "execute" => %{
           "contract_addr" => contract,
           "msg" => Base.encode64(msg),
           "funds" => funds
         }
       }}
    end
  end

  def to_msg(_), do: {:error, :invalid_attrs}

  # --- Private ---

  defp decode_msg(msg) when is_binary(msg), do: String.decode_base64(msg)
  defp decode_msg(_), do: {:error, :invalid_msg}

  defp coin(%{"denom" => denom, "amount" => amount}, opts)
       when is_binary(denom) and is_binary(amount) do
    with {:ok, amount} <- amount(amount),
         {:ok, asset} <- Assets.from_denom(denom, opts) do
      {:ok, Coin.new(asset, amount)}
    end
  end

  defp coin(_, _), do: {:error, :invalid_attrs}

  # As `Rujira.Coin.new/2` reads a string amount: absent is not an amount.
  defp amount(amount) do
    case Amount.new(amount) do
      {:ok, nil} -> {:error, :invalid_amount}
      result -> result
    end
  end

  defp coins(funds) do
    if Enum.all?(funds, &match?(%Coin{amount: amount} when is_integer(amount), &1)),
      do: :ok,
      else: {:error, :invalid_attrs}
  end

  defp encode_term(term) do
    {:ok, JSON.encode!(term)}
  rescue
    _ in [Protocol.UndefinedError, ArgumentError] -> {:error, :invalid_msg}
  end

  defp fund(%Coin{asset: %Asset{}, amount: amount} = coin)
       when is_integer(amount) and amount >= 0 do
    with {:ok, denom} <- Coin.denom(coin) do
      {:ok, %{"denom" => denom, "amount" => Integer.to_string(amount)}}
    end
  end

  defp fund(_), do: {:error, :invalid_attrs}
end
