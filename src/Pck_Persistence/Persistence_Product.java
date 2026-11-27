package Pck_Persistence;

import java.sql.CallableStatement;
import java.sql.Connection;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.ArrayList;

import Pck_DAO.Conexao;
import Pck_Model.Model_Product;

public class Persistence_Product {
    private static final String login = "root";
    private static final String senha = "";

    public void PersInsProduct(Model_Product modelProduct) throws SQLException {
        Conexao oConectar = new Conexao();
        String sql = "{CALL proc_ins_produto(?, ?, ?, ?, ?)}";

        try (Connection conn = oConectar.getConexao(login, senha);
             CallableStatement oCall = conn.prepareCall(sql)) {

            oCall.setInt(1, modelProduct.getCodigo());
            oCall.setString(2, modelProduct.getNome());
            oCall.setDouble(3, modelProduct.getValorProdB());
            oCall.setDouble(4, modelProduct.getValorProdV());
            oCall.setInt(5, modelProduct.getEstoque());
            oCall.execute();
        } finally {
            oConectar.desconectar();
        }
    }

    public void PersUpdProduct(Model_Product modelProduct) throws SQLException {
        Conexao oConectar = new Conexao();
        String sql = "{CALL proc_upd_produto(?, ?, ?, ?, ?)}";

        try (Connection conn = oConectar.getConexao(login, senha);
             CallableStatement oCall = conn.prepareCall(sql)) {

            oCall.setInt(1, modelProduct.getCodigo());
            oCall.setString(2, modelProduct.getNome());
            oCall.setDouble(3, modelProduct.getValorProdB());
            oCall.setDouble(4, modelProduct.getValorProdV());
            oCall.setInt(5, modelProduct.getEstoque());
            oCall.execute();
        } finally {
            oConectar.desconectar();
        }
    }

    public void PersExcProduct(int codigo) throws SQLException {
        Conexao oConectar = new Conexao();
        String sql = "{CALL proc_del_produto(?)}";

        try (Connection conn = oConectar.getConexao(login, senha);
             CallableStatement oCall = conn.prepareCall(sql)) {

            oCall.setInt(1, codigo);
            oCall.execute();
        } finally {
            oConectar.desconectar();
        }
    }

    public ArrayList<Model_Product> listProduct() throws SQLException {
        Conexao oConectar = new Conexao();
        ArrayList<Model_Product> lista = new ArrayList<>();
        String sql = "{CALL proc_selc_produtos()}";

        try (Connection conn = oConectar.getConexao(login, senha);
             CallableStatement oCall = conn.prepareCall(sql);
             ResultSet oResultSet = oCall.executeQuery()) {

            while (oResultSet.next()) {
                Model_Product objProduct = new Model_Product();
                objProduct.setCodigo(oResultSet.getInt("cod_produto"));
                objProduct.setNome(oResultSet.getString("nome_prod"));
                objProduct.setValorProdB(oResultSet.getDouble("valorBruto"));
                objProduct.setValorProdV(oResultSet.getDouble("valorDeVenda"));
                objProduct.setEstoque(oResultSet.getInt("estoque"));
                lista.add(objProduct);
            }
        } finally {
            oConectar.desconectar();
        }

        return lista;
    }
}